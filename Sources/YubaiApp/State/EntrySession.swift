import Foundation
import Observation
import YubaiCore

/// 记一笔会话：打开的记一笔、留着的草稿，以及保存、删除、撤销之后首页要播的动效和回执。
/// 只由 AppStore（`update`、保存动效那几个方法）和记一笔 sheet 改。
@MainActor @Observable final class EntrySession {
    var entrySheet: EntrySheetViewModel?
    /// The closed sheet's draft; reopening brings it back for `EntrySpec.draftLifetime`.
    @ObservationIgnored var retainedEntryDraft: RetainedDraft<EntrySheetDraft>?
    @ObservationIgnored var lastEntryType = EntryType.expense
    @ObservationIgnored var lastEntryAccountID: UUID?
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

    /// A new root: no sheet, no remembered draft or type.
    func reset() {
        entrySheet = nil; retainedEntryDraft = nil; lastEntryType = .expense; lastEntryAccountID = nil
    }
    func cancelSaveMotion() {
        saveToastTask?.cancel(); pendingEntrySave = false; pendingSaveToast = nil; freshEntryIDs = []
        pendingSavedEntryIDs = []; receiptEntryIDs = []; homeEntrySession = false
    }
}
