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
    private var locationKey: String { "ledgerLocation:" + sync.localRepository.directory.path }
    func eraseLocalStorageAndResetLocation() async throws {
        await flushPersistence()
        let previous = sync.ledgerLocation
        // storageBusy holds edits and cloud tasks while the worker erases local files.
        sync.ledgerLocation = .local
        let repository = sync.localRepository
        do { try await ledger.ledgerWriter.submit(invalidatingOnFailure: false) { try repository.eraseAllLocalData() }.value; ledger.persistenceEpoch &+= 1 }
        catch { sync.ledgerLocation = previous; throw error }
        UserDefaults.standard.set(LedgerLocation.local.rawValue, forKey: locationKey)
        sync.pendingUpload = nil; sync.syncChoice = nil; sync.syncStatus = nil
        sync.syncRefreshRequested = false; sync.syncAvailabilityNeedsRefresh = false
        sync.syncMonitor = nil
        sync.locations = LedgerLocations(local: sync.localRepository, cloudDirectory: nil)
    }
    /// `canEditLedger()` without its messages: whether an edit could start right now (to grey a button out).
    var ledgerEditable: Bool {
        !ledger.loadingLedger && !ledger.storageBusy && !ledger.recoveringWriteFailure && !ledger.locked
            && sync.syncChoice == nil && !sync.switchingLedgerLocation && !sync.choosingSyncVersion
    }
    /// Whether 恢复版本 can run now: an editable ledger with no sync and no import organization going (an
    /// organization checkpoint writes outside the storage lock and would land over the restore).
    var restoreAvailable: Bool {
        ledgerEditable && !sync.syncBusy && !sync.checkingCloudAvailability
            && !organizer.organizingPendingImports && organizer.organizingBatchID == nil
    }
    /// Where the person keeps the ledger, as last saved. Unlike `sync.ledgerLocation` this is right even when
    /// the local mirror could not be read and sync setup stopped early.
    var persistedLedgerLocation: LedgerLocation {
        UserDefaults.standard.string(forKey: locationKey).flatMap(LedgerLocation.init(rawValue:)) ?? .local
    }
    func canEditLedger(allowLockedCapture: Bool = false) -> Bool {
        guard !ledger.loadingLedger, !ledger.storageBusy, !ledger.recoveringWriteFailure else { return false }
        guard !ledger.locked || allowLockedCapture else { navigation.error = "请先解锁账本。"; return false }
        guard sync.syncChoice == nil, !sync.switchingLedgerLocation, !sync.choosingSyncVersion else { navigation.error = "请先完成账本位置或同步版本的选择。"; return false }
        return true
    }
    func persist(_ next: Ledger, reason: String, restoring: Bool = false, preservingRecovery: Bool = true) throws -> Ledger {
        try next.validate()
        if isDesignFixture { return next }
        let repository = sync.localRepository, location = sync.ledgerLocation
        let epoch = ledger.persistenceEpoch, revision = ledger.ledgerRevision &+ 1, id = UUID()
        let receipt = ledger.ledgerWriter.submit {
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
        ledger.persistenceTasks[id] = Task { @MainActor in
            defer { ledger.persistenceTasks[id] = nil }
            do {
                let saved = try await receipt.value
                guard ledger.persistenceEpoch == epoch else { return }
                // Adopt unloaded attachment locations only for the newest snapshot.
                let isCurrent = ledger.ledgerRevision == revision
                if isCurrent { adoptPersistedPayloads(saved) }
                if location == .iCloud, isCurrent, revision >= ledger.lastUploadedPersistenceRevision {
                    ledger.lastUploadedPersistenceRevision = revision
                    sync.pendingUpload = saved; sync.pendingUploadPreservingRecovery = preservingRecovery
                    sync.pendingUploadRecoveryReason = reason
                    Task { await synchronizeLedger() }
                }
            } catch {
                guard ledger.persistenceEpoch == epoch else { return }
                ledger.persistenceEpoch &+= 1; ledger.recoveringWriteFailure = true
                stopOrganizingImports()
                cancelEntrySaveMotion(); ledger.clearUndo(); navigation.unsortedUndo = nil; navigation.unsortedUndoRestoration = nil; navigation.billUndo = nil; navigation.toast = nil
                self.navigation.error = error.localizedDescription
                let reload = ledger.ledgerWriter.reset { (try repository.load(), repository.hasPendingSync) }
                do {
                    let (durable, pending) = try await reload.value
                    adoptSyncedLedger(durable)
                    if location == .iCloud { sync.pendingUpload = pending ? durable : nil }
                } catch { ledger.loadFailure = error.localizedDescription }
                ledger.recoveringWriteFailure = false
            }
        }
        return next
    }
    func flushPersistence() async {
        while !ledger.persistenceTasks.isEmpty {
            let tasks = Array(ledger.persistenceTasks.values)
            for task in tasks { await task.value }
        }
    }
    private func clearPendingSyncMarker() async {
        let repository = sync.localRepository
        _ = try? await ledger.ledgerWriter.submit(invalidatingOnFailure: false) { try repository.markPendingSync(false) }.value
    }
    func configureSync() async {
        await waitForLedger()
        await flushPersistence()
        guard sync.syncAllowed, !ledger.storageBusy, ledger.loadFailure == nil else { return }
        guard !sync.syncBusy, !sync.checkingCloudAvailability else { sync.syncAvailabilityNeedsRefresh = true; return }
        sync.checkingCloudAvailability = true; sync.syncAvailabilityNeedsRefresh = false
        defer {
            sync.checkingCloudAvailability = false
            if sync.syncAvailabilityNeedsRefresh, !sync.syncBusy { Task { await configureSync() } }
        }
        let directory = await CloudLedgerMonitor.availableDirectory()
        guard !sync.syncBusy, !ledger.storageBusy else { sync.syncAvailabilityNeedsRefresh = true; return }
        guard let directory else {
            // The latest accepted/upload-pending ledger already lives in Application Support.
            if sync.ledgerLocation == .iCloud { sync.syncStatus = "iCloud 不可用，继续使用本机账本。" }
            sync.ledgerLocation = .local; sync.pendingUpload = nil; sync.syncChoice = nil
            if case .syncVersions? = navigation.sheet { navigation.sheet = nil }
            UserDefaults.standard.set(LedgerLocation.local.rawValue, forKey: locationKey)
            sync.locations = LedgerLocations(local: sync.localRepository, cloudDirectory: nil); sync.syncMonitor = nil
            await clearPendingSyncMarker()
            return
        }
        guard sync.syncChoice == nil else { return }
        if sync.locations.cloud?.directory != directory {
            sync.locations = LedgerLocations(local: sync.localRepository, cloudDirectory: directory, ubiquitous: true)
            sync.syncMonitor = CloudLedgerMonitor(directory: directory, changed: { [weak self] files in
                self?.sync.locations.cloud?.updateDiscoveredFiles(files)
                Task { await self?.synchronizeLedger() }
            }, identityChanged: { [weak self] in
                Task { await self?.configureSync() }
            })
        }
        if UserDefaults.standard.string(forKey: locationKey) == LedgerLocation.iCloud.rawValue {
            sync.ledgerLocation = .iCloud
            let repository = sync.localRepository
            let pending = (try? await ledger.ledgerWriter.submit(invalidatingOnFailure: false) { repository.hasPendingSync }.value) ?? false
            if pending { sync.pendingUpload = ledger.current; sync.pendingUploadPreservingRecovery = true; sync.pendingUploadRecoveryReason = "修改" }
            await synchronizeLedger()
        }
    }
    func switchLedgerLocation(to target: LedgerLocation) async {
        guard canEditLedger(), !sync.syncBusy, target != sync.ledgerLocation else { return }
        guard sync.pendingUpload == nil || target == .local else { navigation.error = "本机修改还未同步，请重试同步或选择冲突版本后再切换。"; return }
        await flushPersistence()
        let locations = sync.locations; var before = ledger.current
        if target == .iCloud { before.preferences.lockEnabled = false }
        sync.switchingLedgerLocation = true
        defer { sync.switchingLedgerLocation = false; finishSyncOperation() }
        sync.syncBusy = true; sync.syncStatus = target == .iCloud ? "正在从 iCloud 读取…" : "正在保存到本机…"
        do {
            if target == .iCloud { try await sync.syncMonitor?.waitForDiscovery() }
            let change = try await Task.detached { try locations.previewSwitch(to: target, current: before) }.value
            sync.syncBusy = false
            let choice = SyncChoice(versions: change.versions, source: change.source, target: target, switching: true)
            if change.needsChoice { presentSyncChoice(choice) }
            else { await chooseSyncVersion(choice, id: change.versions[0].id) }
        } catch { sync.syncBusy = false; sync.syncStatus = error.localizedDescription; self.navigation.error = error.localizedDescription }
    }
    private func presentSyncChoice(_ choice: SyncChoice) {
        sync.syncChoice = choice; sync.syncStatus = "两份账本都已保留，请选择继续使用哪一份。"
        if !ledger.locked, navigation.sheet == nil { navigation.sheet = .syncVersions }
    }
    func cancelSyncLocationChoice() {
        guard sync.syncChoice?.switching == true, !sync.syncBusy else { return }
        sync.syncChoice = nil; navigation.sheet = nil; sync.syncStatus = "已保留当前账本位置。"
    }
    func chooseSyncVersion(_ choice: SyncChoice, id: String) async {
        guard !ledger.locked, !sync.syncBusy else { return }
        let destination: LedgerRepository
        do { destination = try sync.locations.repository(for: choice.target) }
        catch { self.navigation.error = error.localizedDescription; return }
        sync.choosingSyncVersion = true
        await flushPersistence()
        defer { sync.choosingSyncVersion = false; finishSyncOperation() }
        sync.syncBusy = true; sync.syncStatus = "正在保存所选账本…"
        do {
            var selected = try await Task.detached {
                try destination.resolve(choice.versions, choosing: id, source: choice.source,
                                        reason: choice.switching ? "切换存储时的另一版本" : "同步冲突时的另一版本",
                                        prepare: { LedgerMemoryMerge.merge(chosen: $0, others: choice.versions.filter { $0.id != id }.map(\.ledger)) })
            }.value
            selected.preferences.lockEnabled = ledger.current.preferences.lockEnabled
            if choice.target == .iCloud {
                let mirror = sync.localRepository, chosen = selected
                selected = try await ledger.ledgerWriter.submit(invalidatingOnFailure: false) { try mirror.restoreBackup(chosen) }.value
            }
            adoptSyncedLedger(selected)
            resetRootNavigation()
            sync.ledgerLocation = choice.target; sync.syncChoice = nil; sync.pendingUpload = nil
            UserDefaults.standard.set(choice.target.rawValue, forKey: locationKey)
            await clearPendingSyncMarker()
            navigation.sheet = nil; sync.syncStatus = "已使用所选账本，另一版本在本机恢复历史中。"; sync.syncBusy = false
        } catch LedgerSyncError.changed {
            sync.syncBusy = false; sync.syncChoice = nil
            self.navigation.error = "账本又有更新，请查看最新版本后重新选择。"
            if choice.switching { Task { await switchLedgerLocation(to: choice.target) } }
            else { Task { await synchronizeLedger() } }
        } catch { sync.syncBusy = false; sync.syncStatus = error.localizedDescription; self.navigation.error = error.localizedDescription }
    }
    private func finishSyncOperation() {
        sync.syncBusy = false
        if sync.syncAvailabilityNeedsRefresh {
            if !sync.checkingCloudAvailability { Task { await configureSync() } }
        } else if sync.syncRefreshRequested, sync.syncChoice == nil {
            sync.syncRefreshRequested = false
            Task { await synchronizeLedger() }
        }
    }
    private enum SyncResult: Sendable {
        case uploaded(Ledger), loaded(Ledger), conflict([LedgerVersion])
    }
    func synchronizeLedger() async {
        await flushPersistence()
        guard !ledger.storageBusy, sync.ledgerLocation == .iCloud, sync.syncChoice == nil, !ledger.locked, let repository = sync.locations.cloud else { return }
        guard !sync.syncBusy else { sync.syncRefreshRequested = true; return }
        sync.syncRefreshRequested = false
        sync.syncBusy = true
        defer { finishSyncOperation() }
        sync.syncStatus = "正在从 iCloud 读取…"
        let submitted = sync.pendingUpload; let before = ledger.current
        let preservingRecovery = sync.pendingUploadPreservingRecovery
        let recoveryReason = sync.pendingUploadRecoveryReason
        let source = FileLedgerVersionSource(repository: repository)
        do {
            try await sync.syncMonitor?.waitForDiscovery()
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
                if sync.pendingUpload == uploaded, ledger.persistenceTasks.isEmpty { sync.pendingUpload = nil; await clearPendingSyncMarker() }
                sync.syncStatus = sync.pendingUpload == nil ? "已保存到 iCloud。" : "本机修改等待上传…"
            case .loaded(var remote):
                remote.preferences.lockEnabled = ledger.current.preferences.lockEnabled
                if sync.pendingUpload != nil || ledger.current != before {
                    var versions = try await Task.detached { try source.versions() }.value
                    var shared = ledger.current; shared.preferences.lockEnabled = false
                    versions.insert(LedgerVersion(id: "device", ledger: shared, deviceName: "这台设备（尚未同步）"), at: 0)
                    presentSyncChoice(SyncChoice(versions: versions, source: source, target: .iCloud, switching: false))
                } else if remote != ledger.current {
                    let mirror = sync.localRepository, revision = ledger.ledgerRevision, incoming = remote
                    let write = ledger.ledgerWriter.submit(invalidatingOnFailure: false) { try mirror.save(incoming, reason: "接收同步前", requiringUnchanged: true) }
                    remote = try await write.value
                    if ledger.ledgerRevision != revision {
                        var versions = try await Task.detached { try source.versions() }.value
                        var shared = ledger.current; shared.preferences.lockEnabled = false
                        versions.insert(LedgerVersion(id: "device", ledger: shared, deviceName: "这台设备（尚未同步）"), at: 0)
                        presentSyncChoice(SyncChoice(versions: versions, source: source, target: .iCloud, switching: false))
                        return
                    }
                    adoptSyncedLedger(remote); sync.syncStatus = "已读取 iCloud 账本。"
                } else { sync.syncStatus = "已读取 iCloud 账本。" }
            case .conflict(var versions):
                if var pending = sync.pendingUpload { pending.preferences.lockEnabled = false; versions.insert(LedgerVersion(id: "device", ledger: pending, deviceName: "这台设备（尚未同步）"), at: 0) }
                presentSyncChoice(SyncChoice(versions: versions, source: source, target: .iCloud, switching: false))
            }
            if sync.pendingUpload != nil, sync.syncChoice == nil { sync.syncRefreshRequested = true }
        } catch LedgerSyncError.changed {
            sync.syncRefreshRequested = true
        } catch {
            sync.syncStatus = error.localizedDescription
            if await CloudLedgerMonitor.availableDirectory() == nil { sync.syncAvailabilityNeedsRefresh = true }
            // Pending edits and their marker remain local across launch/retry.
        }
    }
}
