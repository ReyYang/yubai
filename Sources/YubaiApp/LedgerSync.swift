import Foundation
import Observation
import YubaiCore
import YubaiDesignSystem

struct SyncChoice {
    var versions: [LedgerVersion]
    var source: FileLedgerVersionSource
    var target: LedgerLocation
    var switching: Bool
}

@MainActor final class CloudLedgerMonitor {
    #if YUBAI_ICLOUD
    private let query = NSMetadataQuery()
    private var observers: [NSObjectProtocol] = []
    private var gathered = false
    init(directory: URL, changed: @escaping @MainActor ([URL]) -> Void, identityChanged: @escaping @MainActor () -> Void) {
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(value: true)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, Notification.Name.NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] notification in
                Task { @MainActor in
                    guard let self else { return }
                    self.query.disableUpdates(); defer { self.query.enableUpdates() }
                    let files = (self.query.results as? [NSMetadataItem] ?? []).compactMap { $0.value(forAttribute: NSMetadataItemURLKey) as? URL }
                        .filter { $0.standardizedFileURL.path.hasPrefix(directory.standardizedFileURL.path + "/") }
                    changed(files)
                    if notification.name == Notification.Name.NSMetadataQueryDidFinishGathering { self.gathered = true }
                }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { _ in Task { @MainActor in identityChanged() } })
        query.start()
    }
    func waitForDiscovery() async throws {
        for _ in 0..<300 {
            if gathered { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw YubaiError.invalid("iCloud 文件列表尚未读取完成，请联网后重试。")
    }
    deinit {
        query.stop()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }
    #else
    init(directory: URL, changed: @escaping @MainActor ([URL]) -> Void, identityChanged: @escaping @MainActor () -> Void) {}
    func waitForDiscovery() async throws {}
    #endif
    static func availableDirectory() async -> URL? {
        #if YUBAI_ICLOUD
        return await Task.detached(priority: .utility) {
            FileManager.default.url(forUbiquityContainerIdentifier: "iCloud.app.yubai.personal")?
                .appendingPathComponent("Documents/Yubai", isDirectory: true)
        }.value
        #else
        return nil
        #endif
    }
}

extension AppStore {
    private var locationKey: String { "ledgerLocation:" + localRepository.directory.path }
    func eraseLocalStorageAndResetLocation() async throws {
        await flushPersistence()
        let previous = ledgerLocation
        // storageBusy holds edits and cloud tasks while the worker erases local files.
        ledgerLocation = .local
        let repository = localRepository
        do { try await ledgerWriter.submit(invalidatingOnFailure: false) { try repository.eraseAllLocalData() }.value; persistenceEpoch &+= 1 }
        catch { ledgerLocation = previous; throw error }
        UserDefaults.standard.set(LedgerLocation.local.rawValue, forKey: locationKey)
        pendingUpload = nil; syncChoice = nil; syncStatus = nil
        syncRefreshRequested = false; syncAvailabilityNeedsRefresh = false
        syncMonitor = nil
        locations = LedgerLocations(local: localRepository, cloudDirectory: nil)
    }
    func canEditLedger(allowLockedCapture: Bool = false) -> Bool {
        guard !loadingLedger, !storageBusy, !recoveringWriteFailure else { return false }
        guard !locked || allowLockedCapture else { error = "请先解锁账本。"; return false }
        guard syncChoice == nil, !switchingLedgerLocation, !choosingSyncVersion else { error = "请先完成账本位置或同步版本的选择。"; return false }
        return true
    }
    func persist(_ next: Ledger, reason: String, restoring: Bool = false, preservingRecovery: Bool = true) throws -> Ledger {
        try next.validate()
        if isDesignFixture { return next }
        let repository = localRepository, location = ledgerLocation
        let epoch = persistenceEpoch, revision = ledgerRevision &+ 1, id = UUID()
        let receipt = ledgerWriter.submit {
            let wasPending = repository.hasPendingSync
            if location == .iCloud { try repository.markPendingSync(true) }
            do {
                if restoring { return try repository.restoreBackup(next) }
                return try repository.save(next, reason: reason, requiringUnchanged: true, preservingRecovery: preservingRecovery)
            } catch {
                if !wasPending { try? repository.markPendingSync(false) }
                throw error
            }
        }
        persistenceTasks[id] = Task { @MainActor in
            defer { persistenceTasks[id] = nil }
            do {
                let saved = try await receipt.value
                guard persistenceEpoch == epoch else { return }
                // Adopt unloaded attachment locations only for the newest snapshot.
                let isCurrent = ledgerRevision == revision
                if isCurrent { adoptPersistedPayloads(saved) }
                if location == .iCloud, isCurrent, revision >= lastUploadedPersistenceRevision {
                    lastUploadedPersistenceRevision = revision
                    pendingUpload = saved; pendingUploadPreservingRecovery = preservingRecovery
                    pendingUploadRecoveryReason = reason
                    Task { await synchronizeLedger() }
                }
            } catch {
                guard persistenceEpoch == epoch else { return }
                persistenceEpoch &+= 1; recoveringWriteFailure = true
                stopOrganizingImports()
                cancelEntrySaveMotion(); clearUndo(); unsortedUndo = nil; unsortedUndoRestoration = nil; billUndo = nil; toast = nil
                self.error = error.localizedDescription
                let reload = ledgerWriter.reset { (try repository.load(), repository.hasPendingSync) }
                do {
                    let (durable, pending) = try await reload.value
                    adoptSyncedLedger(durable)
                    if location == .iCloud { pendingUpload = pending ? durable : nil }
                } catch { loadFailure = error.localizedDescription }
                recoveringWriteFailure = false
            }
        }
        return next
    }
    func flushPersistence() async {
        while !persistenceTasks.isEmpty {
            let tasks = Array(persistenceTasks.values)
            for task in tasks { await task.value }
        }
    }
    private func clearPendingSyncMarker() async {
        let repository = localRepository
        _ = try? await ledgerWriter.submit(invalidatingOnFailure: false) { try repository.markPendingSync(false) }.value
    }
    func configureSync() async {
        await waitForLedger()
        await flushPersistence()
        guard syncAllowed, !storageBusy, loadFailure == nil else { return }
        guard !syncBusy, !checkingCloudAvailability else { syncAvailabilityNeedsRefresh = true; return }
        checkingCloudAvailability = true; syncAvailabilityNeedsRefresh = false
        defer {
            checkingCloudAvailability = false
            if syncAvailabilityNeedsRefresh, !syncBusy { Task { await configureSync() } }
        }
        let directory = await CloudLedgerMonitor.availableDirectory()
        guard !syncBusy, !storageBusy else { syncAvailabilityNeedsRefresh = true; return }
        guard let directory else {
            // The latest accepted/upload-pending ledger already lives in Application Support.
            if ledgerLocation == .iCloud { syncStatus = "iCloud 不可用，继续使用本机账本。" }
            ledgerLocation = .local; pendingUpload = nil; syncChoice = nil
            if case .syncVersions? = sheet { sheet = nil }
            UserDefaults.standard.set(LedgerLocation.local.rawValue, forKey: locationKey)
            locations = LedgerLocations(local: localRepository, cloudDirectory: nil); syncMonitor = nil
            await clearPendingSyncMarker()
            return
        }
        guard syncChoice == nil else { return }
        if locations.cloud?.directory != directory {
            locations = LedgerLocations(local: localRepository, cloudDirectory: directory, ubiquitous: true)
            syncMonitor = CloudLedgerMonitor(directory: directory, changed: { [weak self] files in
                self?.locations.cloud?.updateDiscoveredFiles(files)
                Task { await self?.synchronizeLedger() }
            }, identityChanged: { [weak self] in
                Task { await self?.configureSync() }
            })
        }
        if UserDefaults.standard.string(forKey: locationKey) == LedgerLocation.iCloud.rawValue {
            ledgerLocation = .iCloud
            let repository = localRepository
            let pending = (try? await ledgerWriter.submit(invalidatingOnFailure: false) { repository.hasPendingSync }.value) ?? false
            if pending { pendingUpload = current; pendingUploadPreservingRecovery = true; pendingUploadRecoveryReason = "修改" }
            await synchronizeLedger()
        }
    }
    func switchLedgerLocation(to target: LedgerLocation) async {
        guard canEditLedger(), !syncBusy, target != ledgerLocation else { return }
        guard pendingUpload == nil || target == .local else { error = "本机修改还未同步，请重试同步或选择冲突版本后再切换。"; return }
        await flushPersistence()
        let locations = locations; var before = current
        if target == .iCloud { before.preferences.lockEnabled = false }
        switchingLedgerLocation = true
        defer { switchingLedgerLocation = false; finishSyncOperation() }
        syncBusy = true; syncStatus = target == .iCloud ? "正在从 iCloud 读取…" : "正在保存到本机…"
        do {
            if target == .iCloud { try await syncMonitor?.waitForDiscovery() }
            let change = try await Task.detached { try locations.previewSwitch(to: target, current: before) }.value
            syncBusy = false
            let choice = SyncChoice(versions: change.versions, source: change.source, target: target, switching: true)
            if change.needsChoice { presentSyncChoice(choice) }
            else { await chooseSyncVersion(choice, id: change.versions[0].id) }
        } catch { syncBusy = false; syncStatus = error.localizedDescription; self.error = error.localizedDescription }
    }
    private func presentSyncChoice(_ choice: SyncChoice) {
        syncChoice = choice; syncStatus = "两份账本都已保留，请选择继续使用哪一份。"
        if !locked, sheet == nil { sheet = .syncVersions }
    }
    func cancelSyncLocationChoice() {
        guard syncChoice?.switching == true, !syncBusy else { return }
        syncChoice = nil; sheet = nil; syncStatus = "已保留当前账本位置。"
    }
    func chooseSyncVersion(_ choice: SyncChoice, id: String) async {
        guard !locked, !syncBusy else { return }
        let destination: LedgerRepository
        do { destination = try locations.repository(for: choice.target) }
        catch { self.error = error.localizedDescription; return }
        choosingSyncVersion = true
        await flushPersistence()
        defer { choosingSyncVersion = false; finishSyncOperation() }
        syncBusy = true; syncStatus = "正在保存所选账本…"
        do {
            var selected = try await Task.detached {
                try destination.resolve(choice.versions, choosing: id, source: choice.source,
                                        reason: choice.switching ? "切换存储时的另一版本" : "同步冲突时的另一版本",
                                        prepare: { LedgerMemoryMerge.merge(chosen: $0, others: choice.versions.filter { $0.id != id }.map(\.ledger)) })
            }.value
            selected.preferences.lockEnabled = current.preferences.lockEnabled
            if choice.target == .iCloud {
                let mirror = localRepository, chosen = selected
                selected = try await ledgerWriter.submit(invalidatingOnFailure: false) { try mirror.restoreBackup(chosen) }.value
            }
            adoptSyncedLedger(selected)
            resetRootNavigation()
            ledgerLocation = choice.target; syncChoice = nil; pendingUpload = nil
            UserDefaults.standard.set(choice.target.rawValue, forKey: locationKey)
            await clearPendingSyncMarker()
            sheet = nil; syncStatus = "已使用所选账本，另一版本在本机恢复历史中。"; syncBusy = false
        } catch LedgerSyncError.changed {
            syncBusy = false; syncChoice = nil
            self.error = "账本又有更新，请查看最新版本后重新选择。"
            if choice.switching { Task { await switchLedgerLocation(to: choice.target) } }
            else { Task { await synchronizeLedger() } }
        } catch { syncBusy = false; syncStatus = error.localizedDescription; self.error = error.localizedDescription }
    }
    private func finishSyncOperation() {
        syncBusy = false
        if syncAvailabilityNeedsRefresh {
            if !checkingCloudAvailability { Task { await configureSync() } }
        } else if syncRefreshRequested, syncChoice == nil {
            syncRefreshRequested = false
            Task { await synchronizeLedger() }
        }
    }
    private enum SyncResult: Sendable {
        case uploaded(Ledger), loaded(Ledger), conflict([LedgerVersion])
    }
    func synchronizeLedger() async {
        await flushPersistence()
        guard !storageBusy, ledgerLocation == .iCloud, syncChoice == nil, !locked, let repository = locations.cloud else { return }
        guard !syncBusy else { syncRefreshRequested = true; return }
        syncRefreshRequested = false
        syncBusy = true
        defer { finishSyncOperation() }
        syncStatus = "正在从 iCloud 读取…"
        let submitted = pendingUpload; let before = current
        let preservingRecovery = pendingUploadPreservingRecovery
        let recoveryReason = pendingUploadRecoveryReason
        let source = FileLedgerVersionSource(repository: repository)
        do {
            try await syncMonitor?.waitForDiscovery()
            let result = try await Task.detached { () throws -> SyncResult in
                if let submitted {
                    var shared = submitted; shared.preferences.lockEnabled = false
                    do { try repository.save(shared, reason: recoveryReason, preservingRecovery: preservingRecovery); return .uploaded(submitted) }
                    catch LedgerSyncError.changed { return .conflict(try source.versions()) }
                }
                let versions = try source.versions()
                if versions.count > 1 { return .conflict(versions) }
                // An absent remote ledger is never silently replaced by an empty ledger.
                guard !versions.isEmpty else { throw YubaiError.invalid("iCloud 账本暂不可读，本机副本已保留。请重试或切回仅本机。") }
                return .loaded(try repository.load())
            }.value
            switch result {
            case .uploaded(let uploaded):
                if pendingUpload == uploaded, persistenceTasks.isEmpty { pendingUpload = nil; await clearPendingSyncMarker() }
                syncStatus = pendingUpload == nil ? "已保存到 iCloud。" : "本机修改等待上传…"
            case .loaded(var remote):
                remote.preferences.lockEnabled = current.preferences.lockEnabled
                if pendingUpload != nil || current != before {
                    var versions = try await Task.detached { try source.versions() }.value
                    var shared = current; shared.preferences.lockEnabled = false
                    versions.insert(LedgerVersion(id: "device", ledger: shared, deviceName: "这台设备（尚未同步）"), at: 0)
                    presentSyncChoice(SyncChoice(versions: versions, source: source, target: .iCloud, switching: false))
                } else if remote != current {
                    let mirror = localRepository, revision = ledgerRevision, incoming = remote
                    let write = ledgerWriter.submit(invalidatingOnFailure: false) { try mirror.save(incoming, reason: "接收同步前", requiringUnchanged: true) }
                    remote = try await write.value
                    if ledgerRevision != revision {
                        var versions = try await Task.detached { try source.versions() }.value
                        var shared = current; shared.preferences.lockEnabled = false
                        versions.insert(LedgerVersion(id: "device", ledger: shared, deviceName: "这台设备（尚未同步）"), at: 0)
                        presentSyncChoice(SyncChoice(versions: versions, source: source, target: .iCloud, switching: false))
                        return
                    }
                    adoptSyncedLedger(remote); syncStatus = "已读取 iCloud 账本。"
                } else { syncStatus = "已读取 iCloud 账本。" }
            case .conflict(var versions):
                if var pending = pendingUpload { pending.preferences.lockEnabled = false; versions.insert(LedgerVersion(id: "device", ledger: pending, deviceName: "这台设备（尚未同步）"), at: 0) }
                presentSyncChoice(SyncChoice(versions: versions, source: source, target: .iCloud, switching: false))
            }
            if pendingUpload != nil, syncChoice == nil { syncRefreshRequested = true }
        } catch LedgerSyncError.changed {
            syncRefreshRequested = true
        } catch {
            syncStatus = error.localizedDescription
            if await CloudLedgerMonitor.availableDirectory() == nil { syncAvailabilityNeedsRefresh = true }
            // Pending edits and their marker remain local across launch/retry.
        }
    }
}
