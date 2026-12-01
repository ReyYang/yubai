import Foundation
import Observation
import YubaiCore

/// 记一笔会话：打开的记一笔、留着的草稿，以及保存、删除、撤销之后首页要播的动效和回执。
/// 只由 AppStore（`update`、保存动效那几个方法）和记一笔 sheet 改。
@MainActor @Observable final class EntrySession {
    var entrySheet: EntrySheetViewModel?
    /// The closed sheet's draft; reopening brings it back for `EntrySpec.draftLifetime`.
    @ObservationIgnored var retainedEntryDraft: RetainedDraft<EntrySheetDraft>?
    /// The type and account of the last saved bill, opening the next new one. Remembered per ledger on this
    /// device (like 问余白's recent questions), so they survive a restart; never written into the ledger.
    @ObservationIgnored private(set) var lastEntryType = EntryType.expense
    @ObservationIgnored private(set) var lastEntryAccountID: UUID?
    /// Where they are kept; nil keeps them in memory only (fixtures, UI tests, unit-test stores).
    @ObservationIgnored var habitDefaults: UserDefaults?
    /// The open ledger, kept current by `AppStore`; each ledger remembers its own.
    @ObservationIgnored var ledgerID: UUID? { didSet { if ledgerID != oldValue { loadLastEntry() } } }
    var homeEntrySession = false

    // MARK: Motion triggers
    var entrySaveTrigger = 0
    var entryDeleteTrigger = 0
    var undoTrigger = 0
    var floorWarningTrigger = 0
    var fixedFlowSettleTrigger = 0
    var freshEntryIDs: Set<UUID> = []
    var pendingEntrySave = false
    var receiptEntryIDs: Set<UUID> = []
    var receiptFeedbackTrigger = 0
    @ObservationIgnored var pendingSavedEntryIDs: Set<UUID> = []
    @ObservationIgnored var pendingSaveToast: String?
    @ObservationIgnored var saveToastTask: Task<Void, Never>?

    /// A new root: no sheet and no remembered draft. The last type and account are what this ledger
    /// remembers on this device (in memory only: back to 支出 and no account).
    func reset() {
        entrySheet = nil; retainedEntryDraft = nil; loadLastEntry()
    }
    func rememberLastEntry(type: EntryType, accountID: UUID?) {
        lastEntryType = type; lastEntryAccountID = accountID
        guard let habitDefaults, let key = lastEntryKey else { return }
        var stored = ["type": type.rawValue]
        stored["account"] = accountID?.uuidString
        habitDefaults.set(stored, forKey: key)
    }
    private var lastEntryKey: String? { ledgerID.map { "yubai.lastEntry." + $0.uuidString } }
    private func loadLastEntry() {
        let stored = lastEntryKey.flatMap { habitDefaults?.dictionary(forKey: $0) as? [String: String] }
        lastEntryType = stored?["type"].flatMap(EntryType.init(rawValue:)) ?? .expense
        lastEntryAccountID = stored?["account"].flatMap(UUID.init(uuidString:))
    }
    func cancelSaveMotion() {
        saveToastTask?.cancel(); pendingEntrySave = false; pendingSaveToast = nil; freshEntryIDs = []
        pendingSavedEntryIDs = []; receiptEntryIDs = []; homeEntrySession = false
    }
}
