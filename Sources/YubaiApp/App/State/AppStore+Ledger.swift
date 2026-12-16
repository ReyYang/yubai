import SwiftUI
import LocalAuthentication
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

/// Writing the ledger: every change goes through `update`/`apply`, which persist,
/// swap the ledger in and start the entry motion and toast. Undo, restore and storage too.
extension AppStore {

    /// 升级后第一次：发薪日改成「确认到账才开新周期」，只对下一个发薪日起生效，当前周期不变。
    func enablePaydayConfirmationIfNeeded() {
        guard !ledger.locked, ledger.loadFailure == nil, !sync.switchingLedgerLocation, !sync.choosingSyncVersion,
              ledger.current.paydayConfirmSince == nil, Finance.anchorPlan(in: ledger.current, now: Dates.now) != nil else { return }
        _ = update("发薪确认", recordUndo: false, entryMotion: false, showToast: false) { Finance.enablePaydayConfirmation(&$0, now: Dates.now) }
    }
    /// 启动、解锁、回到前台后各一次。顺序固定：先开启发薪确认，再自动记账单，最后结算周期。
    func runCycleMaintenance() {
        enablePaydayConfirmationIfNeeded()
        autoSettleFixedFlows()
        closeSavingCycles()
        runAutomaticBackupIfDue()
    }
    /// 在前台跨过预记账目的日期或午夜时，也刷新并重新关联。
    func refreshAtPostingDates() async {
        while !Task.isCancelled && !ledger.locked {
            _ = ledger.fundsValue()
            let next = ledger.cachedFunds?.expires ?? Dates.addDays(1, to: Dates.day(Dates.now))
            do { try await Task.sleep(for: .seconds(max(1, next.timeIntervalSince(Dates.now)))) } catch { return }
            guard !Task.isCancelled, !ledger.locked else { return }
            ledger.refreshTimeDerived()
            runCycleMaintenance()
        }
    }
    func closeSavingCycles() {
        guard !ledger.locked, ledger.loadFailure == nil else { return }
        var next = ledger.current
        Savings.closeCycles(&next)
        guard next != ledger.current else { return }
        _ = update("攒钱", recordUndo: false, entryMotion: false, showToast: false) { Savings.closeCycles(&$0) }
    }
    /// What every write does after its own change: savings kept in step, and new entries linked to the wishlist
    /// and the fixed flows they pay. A preview of a write (拍小票's 记完还能花) runs this too, so it shows what saving will.
    nonisolated static func followUp(_ next: inout Ledger, after before: Ledger, now: Date) {
        ButlerSavings.synchronize(&next, now: now)
        // A payday deleted or moved later reopens the period its record closed (YHU-37).
        if next.savingHistory == before.savingHistory { Savings.reopenUnendedCycle(&next, now: now) }
        guard next.entries.count > before.entries.count else { return }
        let oldIDs = Set(before.entries.map(\.id))
        let addedIDs = Set(next.entries.lazy.filter { !oldIDs.contains($0.id) }.map(\.id))
        if next.wishlist.contains(where: { $0.status == .thinking }) { Wishlist.autoLink(&next, addedEntryIDs: addedIDs, now: now) }
        FixedFlows.autoLink(&next, addedEntryIDs: addedIDs, now: now)
    }
    @discardableResult func update(_ reason: String, preservingUpdatedAt: Bool = false, preservingRecovery: Bool = true, undoSnapshot: Ledger? = nil, recordUndo: Bool = true, reportError: Bool = true, entryMotion: Bool = true, allowLockedCapture: Bool = false, showToast: Bool = true, toast: String? = nil, recoveryReason: String? = nil, _ change: (inout Ledger) throws -> Void) -> Bool {
        guard canEditLedger(allowLockedCapture: allowLockedCapture) else { return false }
        guard ledger.loadFailure == nil else { navigation.error = "请先恢复账本，原文件将保持不变。"; return false }
        let before = ledger.current; var next = before
        do {
            try change(&next)
            AppStore.followUp(&next, after: before, now: Dates.now)
            if !preservingUpdatedAt { next.updatedAt = Date() }
            next = try persist(next, reason: recoveryReason ?? reason, preservingRecovery: preservingRecovery)
            let motion = MotionEntryChange(previous: before.entries.map(\.id), previousActive: before.activeEntries.map(\.id), currentActive: next.activeEntries.map(\.id))
            if entryMotion && !motion.saved.isEmpty {
                entry.freshEntryIDs = motion.saved; entry.pendingEntrySave = true
                entry.pendingSavedEntryIDs.formUnion(motion.saved)
            }
            if entryMotion && !motion.deleted.isEmpty { entry.entryDeleteTrigger &+= 1 }
            setLedger(next)
            if allowLockedCapture { ledger.undoLedger = nil; ledger.undoLabel = nil; navigation.toast = nil }
            if !recordUndo && !preservingUpdatedAt {
                // A whole-ledger snapshot taken before this write would now roll it back too (分类…).
                ledger.clearUndo()
            }
            if recordUndo {
                navigation.unsortedUndo = nil
                // Only a change the person sees replaces the delete bar; quiet background writes leave it.
                if showToast { navigation.billUndo = nil }
                ledger.undoLedger = undoSnapshot ?? before; ledger.undoLabel = reason
                if showToast {
                    let message = toast ?? resultToast(reason, before: before, after: next)
                    if entryMotion && !motion.saved.isEmpty { entry.saveToastTask?.cancel(); entry.pendingSaveToast = message; navigation.toast = nil }
                    else { navigation.toast = message }
                }
            }
            return true
        } catch { if reportError { self.navigation.error = error.localizedDescription }; return false }
    }
    private func resultToast(_ reason: String, before: Ledger, after: Ledger) -> String {
        let old = Dictionary(uniqueKeysWithValues: before.entries.map { ($0.id, $0) })
        if after.entries.contains(where: { $0.deletedAt != nil && old[$0.id]?.deletedAt == nil }) { return "已删掉" }
        let added = after.entries.filter { old[$0.id] == nil && $0.deletedAt == nil }.count
        if added > 0 { return "已记下 \(added) 笔" }
        if after.accounts.contains(where: { a in !before.accounts.contains { $0.id == a.id } }) { return "已加好" }
        if after.plans.contains(where: { p in p.stoppedAt != nil && before.plans.first { $0.id == p.id }?.stoppedAt == nil }) { return "已停掉" }
        if after.entries.contains(where: { old[$0.id]?.deletedAt != nil && $0.deletedAt == nil }) { return "已放回" }
        if after.savingsTransfers.count > before.savingsTransfers.count, let transfer = after.savingsTransfers.last {
            return transfer.direction == .take ? "已拿出" : "已放回"
        }
        if reason == "清掉最近删除" { return "已清掉最近删除" }
        if reason.hasPrefix("删除") { return "已删掉" }
        if reason.hasPrefix("添加") { return "已加好" }
        return "已改好"
    }
    func purgeExpiredEntries() {
        var next = ledger.current
        guard RecentlyDeleted.purge(in: &next) > 0 else { return }
        _ = update("清掉过期账目", recordUndo: false, entryMotion: false, showToast: false) { $0 = next }
    }
    /// Prepare the full import off the main actor, then publish one atomic update.
    func commitImport(_ preview: ImportPreview?, data: Data?, confirmedNewCategories: Set<String> = []) async throws -> ImportBatch? {
        let before = ledger.current
        let now = Dates.now
        let preparation = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            var next = before
            let batch: ImportBatch?
            if let preview, let data, !preview.selectedEntries.isEmpty {
                batch = try BillImporter.commit(preview, data: data, confirmedNewCategories: confirmedNewCategories, to: &next, now: now)
            } else { batch = nil }
            try next.validate()
            try Task.checkCancellation()
            return (ledger: next, batch: batch)
        }
        let prepared = try await withTaskCancellationHandler {
            try await preparation.value
        } onCancel: { preparation.cancel() }
        try Task.checkCancellation()
        guard ledger.current == before, !ledger.locked else {
            throw YubaiError.invalid("账本刚有变化，请重试这一步。")
        }
        guard update("导入账单", { $0 = prepared.ledger }) else { return nil }
        return prepared.batch
    }
    @discardableResult func apply(_ changeSet: ChangeSet, label: String, silently: Bool = false, recordUndo: Bool = true, continuingImportOrganization: Bool = false, finishing: (inout Ledger) throws -> Void = { _ in }) -> Bool {
        applyReporting(changeSet, label: label, silently: silently, recordUndo: recordUndo,
                       continuingImportOrganization: continuingImportOrganization, finishing: finishing) != nil
    }
    /// Same as `apply`, returning the items `ChangeSet.apply` skipped (with reasons), or nil when nothing was saved.
    /// Silent callers (问余白's 审批卡) report the skips themselves instead of a generic 已改好.
    func applyReporting(_ changeSet: ChangeSet, label: String, silently: Bool = false, recordUndo: Bool = true, continuingImportOrganization: Bool = false, finishing: (inout Ledger) throws -> Void = { _ in }) -> [String]? {
        guard !continuingImportOrganization || organizer.execution != nil else { return nil }
        var skipped: [String] = []
        let batchCapture = changeSet.items.count > 1 && changeSet.items.allSatisfy { if case .addEntry = $0 { return true }; return false }
        let saved = update(label, preservingRecovery: !continuingImportOrganization,
                           undoSnapshot: continuingImportOrganization ? organizer.execution?.before : nil, recordUndo: recordUndo, entryMotion: !silently,
                           allowLockedCapture: ledger.locked && continuingImportOrganization && organizer.continuesInBackground,
                           showToast: !silently, recoveryReason: batchCapture ? "批量记账" : nil) { ledger in
            if !changeSet.items.isEmpty { skipped = try changeSet.apply(to: &ledger) }
            else if changeSet.source != "导入整理" { try changeSet.validateStructure() }
            try finishing(&ledger)
            ledger.pendingChanges.removeAll { $0.id == changeSet.id }
            for i in ledger.cards.indices where ledger.cards[i].action == .confirmChangeSet(changeSet.id) {
                ledger.cards[i].dismissedAt = Dates.now
            }
        }
        if saved, !silently, !skipped.isEmpty { navigation.toast = "已改好 · " + label + "；" + skipped.joined(separator: "；") }
        return saved ? skipped : nil
    }
    func publishOrganizationCheckpoint(_ next: Ledger, pending: PendingImportOrganization, salary: SalaryCandidate?, day: Date, derived: LedgerDerivedSnapshot) {
        if ledger.current != next {
            ledger.prepare(derived: derived, pending: pending, salary: salary, day: day)
            setLedger(next)
        }
        ledger.undoLedger = organizer.execution?.before; ledger.undoLabel = "导入整理"
    }
    func autoSettleFixedFlows() {
        guard !ledger.locked, ledger.loadFailure == nil, sync.syncChoice == nil, !sync.switchingLedgerLocation, !sync.choosingSyncVersion else { return }
        let now = Dates.now
        let posted = Set(ledger.current.entries.filter { entry in
            entry.deletedAt == nil && entry.date <= now && entry.recordedAt.map { $0 < entry.date } == true
        }.map(\.id))
        if !posted.isEmpty {
            var next = ledger.current
            FixedFlows.autoLink(&next, addedEntryIDs: posted, now: now)
            if next != ledger.current { _ = update("固定账单", recordUndo: false, entryMotion: false, showToast: false) { $0 = next } }
        }
        guard let change = FixedFlows.autoSettle(in: ledger.current, now: now) else { return }
        cancelEntrySaveMotion()
        // Background bookkeeping: no undo snapshot, so it can neither be undone by accident nor undo a later 撤销.
        if apply(change, label: "自动记下", silently: true, recordUndo: false), navigation.toast != Self.noPasscodeNotice { navigation.toast = nil }
    }

    func undo() {
        if let notice = navigation.unsortedUndo { _ = undoUnsorted(notice.id); return }
        if let notice = navigation.billUndo { undoBillDeletion(notice.id); return }
        guard canEditLedger(), let previous = ledger.undoLedger else { return }
        do {
            setLedger(try persist(previous, reason: "撤销"))
            cancelEntrySaveMotion()
            entry.undoTrigger &+= 1; ledger.undoLedger = nil; ledger.undoLabel = nil; navigation.toast = "已撤销"
        } catch { self.navigation.error = error.localizedDescription }
    }
    func openEntrySheet(_ prefill: QuickEntryPrefill? = nil) {
        if let current = entry.entrySheet {
            if current.leaving {
                // The old sheet is already on its way out; finish it now so this tap opens the next one.
                let session = entry.homeEntrySession
                closeEntrySheet(current.id)
                if entry.homeEntrySession != session { entry.homeEntrySession = session }
            } else {
                guard prefill != nil else { return }
                current.retainDraft()
            }
        }
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        if navigation.sheet != nil { navigation.sheet = nil }
        if navigation.sheetSource != nil { navigation.sheetSource = nil }
        entry.entrySheet = EntrySheetViewModel(store: self, prefill: prefill)
    }

    /// Tapping a bill edits it. A bill still waiting to be paid back opens its card instead,
    /// because 收到 lives there and nowhere else.
    func openBill(_ id: UUID) {
        let current = ledger.current
        guard let entry = current.activeEntries.first(where: { $0.id == id }) else { return }
        if current.billsAwaitingRecovery(now: ledger.financialNow).contains(id) { navigation.billCardID = id }
        else { openBillEditor(entry) }
    }

    func openBillEditor(_ entry: Entry, categoryOnly: Bool = false) {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        if navigation.sheet != nil { navigation.sheet = nil }
        if navigation.sheetSource != nil { navigation.sheetSource = nil }
        self.entry.entrySheet = EntrySheetViewModel(store: self, prefill: QuickEntryPrefill(copying: entry, date: entry.date, keepLink: true),
                                         editingID: entry.id, categoryOnly: categoryOnly)
    }

    /// 整理分类's 全部: 记一笔's all-categories panel for `entry`, handing the pick back instead of saving.
    /// The caller hosts it, so it shows above the page even inside a system sheet.
    func categoryPicker(for entry: Entry, pick: @escaping (CategoryAssignment) -> Void) -> EntrySheetViewModel {
        let model = EntrySheetViewModel(store: self, prefill: QuickEntryPrefill(copying: entry, date: entry.date, keepLink: true),
                                        editingID: entry.id, categoryOnly: true)
        model.onPick = pick
        return model
    }

    func closeEntrySheet(_ id: UUID) {
        guard let model = entry.entrySheet, model.id == id else { return }
        entry.entrySheet = nil
        finishEntrySaveMotion(showToastImmediately: model.didSave)
        entry.homeEntrySession = false
    }
    func setEntrySaveToast(_ message: String) {
        if entry.pendingEntrySave { entry.pendingSaveToast = message }
        else if entry.homeEntrySession && !entry.receiptEntryIDs.isEmpty && entry.freshEntryIDs.isSubset(of: entry.receiptEntryIDs) { return }
        else { navigation.toast = message }
    }
    func cancelEntrySaveMotion() { entry.cancelSaveMotion() }
    func finishEntrySaveMotion(showToastImmediately: Bool = false) {
        guard entry.pendingEntrySave, navigation.sheet == nil, entry.entrySheet == nil, !ledger.locked else { return }
        entry.pendingEntrySave = false
        entry.entrySaveTrigger &+= 1
        let message = entry.pendingSaveToast; entry.pendingSaveToast = nil
        let trigger = entry.entrySaveTrigger
        entry.saveToastTask?.cancel()
        let feedback = HomeEntryFeedback.make(savedIDs: entry.pendingSavedEntryIDs, fromHome: entry.homeEntrySession, ledger: ledger.current, now: Dates.now)
        entry.pendingSavedEntryIDs = []
        if !feedback.highlightedIDs.isEmpty {
            entry.receiptEntryIDs = feedback.highlightedIDs; entry.receiptFeedbackTrigger &+= 1
        }
        if showToastImmediately, let message {
            navigation.toast = message
            return
        }
        if !feedback.needsToast { return }
        entry.saveToastTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(YubaiMotion.saveToastDelay)) } catch { return }
            guard !Task.isCancelled, entry.entrySaveTrigger == trigger, !ledger.locked, navigation.sheet == nil, entry.entrySheet == nil, navigation.toast == nil else { return }
            navigation.toast = message
        }
    }
    func openSavingPage() {
        if ledger.loadingLedger || ledger.locked { navigation.pendingSavingPage = true; return }
        navigation.sheet = nil; navigation.settingsSheet = .saving
    }
    enum VersionRestore: Equatable {
        /// Written to disk and adopted; the app is home.
        case restored
        /// Did not happen, with the reason to show in place of the consequence line.
        case failed(String)
        /// The ledger is busy loading or writing for a moment: nothing happened, nothing to report.
        case notNow
    }
    /// What a restore puts back: a version this device kept, or a ledger read from a `.yubaibackup` file.
    enum RestoreSource: Sendable {
        case version(Recovery)
        case backup(Ledger)
    }

    /// 恢复版本: reads the kept version, writes it as the ledger, and only after the disk write has finished
    /// adopts it and goes home. See `restore(_:toast:)`.
    func restoreVersion(_ recovery: Recovery) async -> VersionRestore {
        await restore(.version(recovery), toast: "已恢复到所选版本")
    }
    /// 从备份恢复: the same pipeline as 恢复版本, so a backup restored over an unreadable iCloud ledger is marked
    /// for upload too, and 已恢复 is said only once it is on disk.
    func restoreBackup(_ restored: Ledger) async -> VersionRestore {
        await restore(.backup(restored), toast: "账本已恢复，原账本已保留")
    }

    /// The one restore pipeline. Runs as a storage operation (no edit, sync or shortcut can write in between), after
    /// every pending write; marks an iCloud ledger's restore for upload before writing it; adopts it only once
    /// `ledgerWriter.reset` has it on disk; then uploads it. A failed read or write leaves everything as it was and says why.
    /// After an unreadable ledger the lock is worked out again from the restored ledger, as a launch would.
    private func restore(_ source: RestoreSource, toast: String) async -> VersionRestore {
        // A load, a storage operation or a write-failure recovery in progress: a moment, not a failure.
        guard !ledger.loadingLedger, !ledger.storageBusy, !ledger.recoveringWriteFailure else { return .notNow }
        guard canEditLedger() else {
            let reason = navigation.error
            navigation.error = nil
            return reason.map(VersionRestore.failed) ?? .notNow
        }
        guard restoreAvailable, organizer.execution == nil, !organizer.preparing else { return .notNow }
        ledger.storageBusy = true
        defer { finishStorageOperation() }
        await flushPersistence()
        let revision = ledger.ledgerRevision, repository = sync.localRepository
        // An unreadable ledger stopped sync setup before it learned the location: use the saved one, so an iCloud
        // ledger's restore is marked for upload and the cloud copy cannot overwrite it later.
        let unreadable = ledger.loadFailure != nil
        let location = unreadable ? persistedLedgerLocation : sync.ledgerLocation
        let read: @Sendable () throws -> Ledger = {
            switch source {
            case .version(let recovery): return try repository.readRecovery(recovery)
            case .backup(let backup): return backup
            }
        }
        do {
            let saved: Ledger
            if isDesignFixture {
                saved = try await ledger.ledgerWriter.submit(invalidatingOnFailure: false) { try read() }.value
            } else {
                // `reset` runs even on a queue a failed save has shut (the very case that leaves a ledger unreadable),
                // and reopens it once the restored ledger is on disk.
                saved = try await ledger.ledgerWriter.reset {
                    let restored = try read()
                    try restored.validate()
                    let wasPending = repository.hasPendingSync
                    if location == .iCloud { try repository.markPendingSync(true) }
                    do { return try repository.restoreBackup(restored) } catch {
                        if !wasPending { try? repository.markPendingSync(false) }
                        throw error
                    }
                }.value
            }
            // Nothing should have changed the ledger meanwhile (storage was busy); if it did, the disk now holds the
            // restored version and the app follows the disk.
            if ledger.ledgerRevision != revision { ledger.persistenceEpoch &+= 1 }
            cancelEntrySaveMotion(); setLedger(saved); resetRootNavigation(); ledger.loadFailure = nil; navigation.billUndo = nil
            ledger.clearUndo(); navigation.toast = toast; navigation.sheet = nil
            // An unreadable ledger was never locked at launch (there was nothing to show): the restored one is, as a
            // launch would lock it, before anything of it is shown.
            if unreadable { ledger.locked = lockActive }
            if !isDesignFixture, location == .iCloud {
                // Set before storage is released (the deferred finish): no older pending upload can go out first
                // and put the cloud's copy back over the restore.
                ledger.lastUploadedPersistenceRevision = ledger.ledgerRevision
                sync.pendingUpload = saved; sync.pendingUploadPreservingRecovery = true
                sync.pendingUploadRecoveryReason = "恢复版本"
                // Sync was never set up for an unreadable ledger: setting it up now uploads the pending restore
                // (once unlocked, when the restored ledger is locked).
                Task { if unreadable { await configureSync() } else { await synchronizeLedger() } }
            }
            return .restored
        } catch { return .failed(error.localizedDescription) }
    }
    /// Waits for every write submitted so far to reach the disk. False when one failed since `epoch` (the app then
    /// went back to the disk's copy), so nothing may be reported as saved.
    func persistenceSucceeded(since epoch: UInt64) async -> Bool {
        await flushPersistence()
        return ledger.persistenceEpoch == epoch && ledger.loadFailure == nil
    }
    func adoptPersistedPayloads(_ next: Ledger) { setLedger(next) }
    func adoptSyncedLedger(_ next: Ledger) {
        cancelEntrySaveMotion(); setLedger(next); ledger.loadFailure = nil; ledger.undoLedger = nil; ledger.undoLabel = nil; navigation.billUndo = nil
    }
    func recordSuccessfulBackup(of ledgerID: UUID, at date: Date) {
        guard ledger.current.id == ledgerID else { return }
        if update("记录备份时间", preservingUpdatedAt: true, recordUndo: false, entryMotion: false, showToast: false, { LedgerBackup.recordDone(in: &$0.preferences, now: date) }) {
            // Undoing the preceding edit must not forget a successfully exported backup.
            if var previous = ledger.undoLedger {
                LedgerBackup.recordDone(in: &previous.preferences, now: date)
                ledger.undoLedger = previous
            }
        }
    }
    @discardableResult func deleteOldScreenshots(months: Int, now: Date) async -> Bool {
        guard canEditLedger(), ledger.loadFailure == nil else { return false }
        guard !sync.syncBusy, !sync.checkingCloudAvailability else { return false }
        guard organizer.execution == nil, !organizer.preparing else { return false }
        let count = StorageAttachments.oldScreenshots(in: ledger.current, months: months, now: now).count
        guard count > 0 else { return false }
        ledger.storageBusy = true
        defer { finishStorageOperation() }
        await flushPersistence()
        guard ledger.loadFailure == nil else { return false }
        let repository = sync.localRepository, snapshot = ledger.current, location = sync.ledgerLocation
        do {
            let saved = try await ledger.ledgerWriter.submit(invalidatingOnFailure: false) {
                let wasPending = repository.hasPendingSync
                do {
                    if location == .iCloud { try repository.markPendingSync(true) }
                    return try repository.deleteOldScreenshots(from: snapshot, months: months, now: now)
                } catch {
                    if !wasPending { try? repository.markPendingSync(false) }
                    throw error
                }
            }.value
            cancelEntrySaveMotion(); setLedger(saved); ledger.clearUndo()
            if location == .iCloud { sync.pendingUpload = saved; sync.pendingUploadPreservingRecovery = true; sync.pendingUploadRecoveryReason = "删除旧截图"; Task { await synchronizeLedger() } }
            navigation.toast = "已删掉 \(count) 张截图"
            return true
        } catch { self.navigation.error = error.localizedDescription; return false }
    }
    @discardableResult func clearStorageHistory() async -> Bool {
        guard canEditLedger() else { return false }
        guard !sync.syncBusy else { navigation.error = "请等同步完成后再清除恢复历史。"; return false }
        guard organizer.execution == nil, !organizer.preparing else { return false }
        ledger.storageBusy = true
        defer { finishStorageOperation() }
        await flushPersistence()
        let repository = sync.localRepository
        do {
            try await ledger.ledgerWriter.submit(invalidatingOnFailure: false) { try repository.clearRecoveryHistory() }.value
            ledger.clearUndo(); navigation.toast = "已清除恢复历史"; return true
        } catch { self.navigation.error = error.localizedDescription; return false }
    }
    @discardableResult func eraseAllDeviceData() async -> Bool {
        guard canEditLedger() else { return false }
        guard !sync.syncBusy, !sync.checkingCloudAvailability else { navigation.error = "请等同步完成后再抹掉本机数据。"; return false }
        ledger.storageBusy = true
        defer { finishStorageOperation() }
        do {
            stopOrganizingImports()
            await organizer.pendingTask?.value
            await organizer.importTask?.value
            try await eraseLocalStorageAndResetLocation()
            cancelEntrySaveMotion(); setLedger(Ledger()); ledger.clearUndo()
            ledger.loadFailure = nil; ledger.locked = false; navigation.importedURL = nil; navigation.sheet = nil; navigation.sheetSource = nil; navigation.queuedCapture = nil
            navigation.destination = .ledger; navigation.toast = nil; organizer.errors.removeAll(); overview.reviewPeriodSheet = nil; overview.accountValuationTarget = nil; navigation.ledgerPreset = nil
            return true
        } catch { self.navigation.error = error.localizedDescription; return false }
    }
    func flushBeforeSuspension() {
        #if os(iOS)
        let assertion = UIApplication.shared.beginBackgroundTask(withName: "保存账本", expirationHandler: nil)
        Task { @MainActor in
            await flushPersistence()
            await ledger.ledgerWriter.flush()
            if assertion != .invalid { UIApplication.shared.endBackgroundTask(assertion) }
        }
        #endif
    }
    private func finishStorageOperation() {
        ledger.storageBusy = false
        if sync.syncAvailabilityNeedsRefresh { Task { await configureSync() } }
    }
    /// Going to the background with the lock on. The lock only covers the app from its own window (`SecurityShield`):
    /// pages, sheets, cards, 问余白 and unsaved draft pages all stay underneath as they were. A 记一笔 already saved
    /// or discarded was only animating away, so it goes now: after unlocking it would come back unsavable, or reopen
    /// what the person had just closed (draft pages leave the registry the moment they are saved or discarded). A
    /// shortcut waiting on a draft stays bound to it and asks again after unlocking
    /// (`NavigationState.reissueCaptureAfterUnlock`); one whose 放弃改动 was accepted is queued and opens after unlocking.
    func lockForBackground() {
        if let sheet = entry.entrySheet, sheet.didSave || sheet.leaving { entry.entrySheet = nil }
        cancelEntrySaveMotion()
        // 问余白 stops what it is asking (nothing goes out while locked); the conversation stays.
        ask.cancel()
        navigation.toast = nil; navigation.warning = nil
        ledger.locked = true
    }
    /// Back after `away` in the background: unsaved drafts left longer than `EntrySpec.draftLifetime` are dropped.
    func dropDraftsLeft(for away: Duration) {
        guard away >= EntrySpec.draftLifetime else { return }
        entry.entrySheet = nil; entry.retainedEntryDraft = nil
        // Every registered draft page, wherever it is pushed (导入's 拍小票 included), and the shortcut waiting on one.
        navigation.clearDrafts()
    }
    /// A tap on 解锁 (`useBiometrics`) or 用手机密码. The lock screen's amber bar goes away on the tap and comes
    /// back only for what the person can act on (canvas C1-Lock-Fail / -Locked); a cancel shows nothing.
    /// The biometry state is read again after every try, so a lockout stays shown past a cancelled passcode prompt.
    func unlock(useBiometrics: Bool = true) async {
        navigation.lockFeedback = nil
        #if DEBUG && targetEnvironment(simulator)
        if UITestSupport.scriptedLock { ledger.locked = false; return }
        #endif
        let context = LAContext()
        context.localizedFallbackTitle = "用设备密码"
        let policy: LAPolicy = useBiometrics ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        var failure: NSError?
        let available = context.canEvaluatePolicy(policy, error: &failure)
        if useBiometrics, !available, failure?.code == LAError.biometryLockout.rawValue {
            refreshLockBiometry()
            return
        }
        do {
            if try await context.evaluatePolicy(available ? policy : .deviceOwnerAuthentication, localizedReason: "解锁你的余白账本") {
                // The lock kept whatever sheet was open; the sync banner offers the choice when one is.
                ledger.locked = false; if sync.syncChoice != nil, navigation.sheet == nil { navigation.sheet = .syncVersions }
            }
        } catch let error as LAError {
            switch error.code {
            case .userFallback: await unlock(useBiometrics: false); return
            // No biometry after all (for one, 不允许 on the first Face ID prompt): the phone passcode instead.
            case .biometryNotAvailable, .biometryNotEnrolled:
                refreshLockBiometry()
                if useBiometrics { await unlock(useBiometrics: false); return }
                navigation.error = "未能解锁。可以重试 Face ID、Touch ID 或设备密码。"
            case .passcodeNotSet:
                // The notice bar would offer 撤销 for whatever was changed before the lock; it must not.
                ledger.locked = false; ledger.clearUndo(); navigation.toast = Self.noPasscodeNotice
            case .userCancel, .systemCancel, .appCancel, .biometryLockout: break
            case .authenticationFailed: navigation.lockFeedback = .notRecognized
            default: navigation.error = "未能解锁。可以重试 Face ID、Touch ID 或设备密码。"
            }
        } catch { navigation.error = "未能解锁。可以重试 Face ID、Touch ID 或设备密码。" }
        refreshLockBiometry()
    }
    /// The fixture boards keep the drawn Face ID phone; otherwise the phone says.
    func refreshLockBiometry() {
        let next = redrawFixture?.isLock == true ? redrawFixture!.lockBiometry : LockBiometryState.read()
        if navigation.lockBiometry != next { navigation.lockBiometry = next }
    }
    static let noPasscodeNotice = "手机没设密码，账本锁已关"
    /// Without a phone passcode the ledger lock protects nothing and would keep the ledger shut for good, so
    /// it counts as off (owner 2026-12-01). Nothing is written: the preference comes back by itself once the
    /// phone has a passcode, and an iCloud ledger is not re-uploaded just for this.
    static var devicePasscodeSet: Bool {
        var failure: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &failure) { return true }
        return failure?.code != LAError.passcodeNotSet.rawValue
    }
    /// The widget, notifications, shortcuts and the app-switcher cover still read `lockEnabled` on purpose:
    /// keeping those private while the person asked for a lock costs nothing and leaks nothing.
    var lockActive: Bool {
        guard settingsFixture == nil else { return ledger.current.preferences.lockEnabled }
        #if DEBUG && targetEnvironment(simulator)
        if UITestSupport.scriptedLock { return true }
        #endif
        return ledger.current.preferences.lockEnabled && Self.devicePasscodeSet
    }
}
