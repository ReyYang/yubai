import Foundation
import Observation
import YubaiCore

/// 导航与呈现：在哪个标签页、哪张 sheet、提示条、撤销条、错误，以及根页面的路由和滚动请求。
/// 只由 AppStore 和视图的动作改；不读账本。
@MainActor @Observable final class NavigationState {
    var destination: Destination = .ledger
    private(set) var navigationRevision: UInt64 = 0
    var tabRouteRequest: TabRoute?
    var dismissedAccountID: UUID?
    var fixtureRoutes: [TabRoute] = []
    var rootScrollRequest: [Destination: Int] = [:]
    /// 「看花在哪」等入口：`destination = .ledger` 同时设置；账本页读后清空。
    var ledgerPreset: LedgerPreset?
    var entryFilterRequest: UUID?
    var entryFilterDate: Date?
    #if os(iOS)
    var pagingLocked = false
    #endif

    // MARK: Sheets
    /// 导入 leaving takes the 拍小票 it hosts (`importReceipt`) with it.
    var sheet: AppSheet? { didSet { if importReceipt != nil, sheet?.id != AppSheet.imports.id { importReceipt = nil } } }
    var sheetSource: String?
    var settingsSheet: SettingsSheet?
    /// 加固定收支 / 改固定收支: the self-drawn reveal sheet over the root.
    var fixedFlowEditor: FixedFlowEditorRequest? { didSet { dropOrphanedCapture() } }
    /// 拍小票: the camera first, then the self-drawn reveal sheet over the root.
    var receipt: ReceiptRequest? { didSet { dropOrphanedCapture() } }
    /// 拍小票 opened from 导入, over 导入's own sheet: registered here so a shortcut sees its changes too.
    var importReceipt: ReceiptRequest? { didSet { dropOrphanedCapture() } }
    var pendingQuickSheet: AppSheet?
    /// A shortcut's sheet held back while the 固定收支 or 拍小票 request `owner` asks whether to drop its changes.
    var captureAwaitingDiscard: PendingCapture?
    /// 不保存 was accepted: the shortcut opens once its draft (`owner`) has gone, after the close spring or, when a
    /// lock removes that draft first, after unlocking. A newer shortcut replaces it.
    var captureAfterLeave: PendingCapture?
    var pendingSavingPage = false
    var pendingOpenURL: URL?
    var importedURL: URL?
    /// Drafts the settings pages keep while their sheets come and go.
    var onboarding = OnboardingDraft()

    // MARK: Messages
    var error: String?
    /// The lock screen's amber bar after an unlock that did not work.
    var lockFeedback: LockFeedback?
    /// 恢复版本's confirm sheet: which version and how its restore is going. Kept here, not in the page, so a
    /// lock (which takes the pages down) or the page going away loses neither a restore in flight nor its failure.
    var versionRestore: VersionRestoreState?
    /// How many 恢复版本 pages are up; with none, the root shows the confirm sheet itself.
    var versionPagesShown = 0
    /// What the phone's biometry allows right now (refreshed on the lock screen and after each try).
    var lockBiometry = LockBiometryState(kind: .none)
    /// 出错的第二类：不丢数据也不要授权的失败，底部琥珀提示条。一次一条，新的替换旧的。
    var warning: WarningBar?
    var errorHosts: [UUID] = []
    var toastRevision = 0
    var toast: String? { didSet { if toast != nil { toastRevision &+= 1 }; toastDeadline = nil } }
    /// Set right after `toast` for a bar that ends at a fixed time (改分类's 撤销, like a deletion's).
    var toastDeadline: Date?

    // MARK: Home bill row
    /// 常用: the long-press menu on 记一笔.
    var oftenMenu = HomeFixture.current?.isOften == true
    /// The bill whose long-press menu is open.
    var billMenu: BillMenuRequest?
    /// Opening bumps `billCardOpening`, even for the card already showing, so a card tapped again while it
    /// fades opens afresh and the fading one's late close cannot dismiss it.
    var billCardID: UUID? { didSet { if billCardID != nil { billCardOpening &+= 1 } } }
    private(set) var billCardOpening = 0
    /// The last home deletion’s 撤销 bar. Clears at its deadline or when the app enters the background.
    var billUndo: BillUndoNotice?
    @ObservationIgnored var billUndoExpiry: Task<Void, Never>?
    var unsortedUndo: UnsortedUndoNotice?
    var unsortedUndoRestoration: UnsortedUndoRestoration?

    // MARK: Settings busy flags
    var updatingWeeklyPush = false

    /// Back to 首页 with nothing pushed. The other objects reset their own parts (`AppStore.resetRootNavigation`).
    func resetRoot() {
        destination = .ledger; ledgerPreset = nil
        dismissedAccountID = nil
        billCardID = nil
        unsortedUndo = nil; unsortedUndoRestoration = nil
        #if os(iOS)
        if pagingLocked { pagingLocked = false }
        #endif
        clearRevealDrafts()
        navigationRevision &+= 1
    }
}

/// A failure that loses nothing and needs no permission: the reason, and where to fix it when there is one place.
struct WarningBar: Equatable, Identifiable {
    enum Action: Equatable {
        case storage
        var title: String {
            switch self { case .storage: "看存储空间" }
        }
    }
    var id = UUID()
    let message: String
    var action: Action? = nil

    /// The third kind keeps the system dialog: the ledger cannot be read, or iOS has to grant something.
    static func needsDialog(_ message: String, ledgerUnreadable: Bool) -> Bool {
        ledgerUnreadable || ["权限", "授权", "相机", "相册", "通知没开"].contains { message.contains($0) }
    }
    /// The bar shows the reason only: a trailing 。 reads as a sentence.
    static func reason(_ message: String) -> String {
        message.hasSuffix("。") ? String(message.dropLast()) : message
    }
}

/// A shortcut waiting on a draft's discard confirm. Each one has its own `id` (its token): the confirm and its
/// buttons answer this request only, never one an earlier or later shortcut left.
struct PendingCapture {
    let id = UUID()
    /// The request whose sheet asks: the top one with changes.
    let owner: UUID
    let sheet: AppSheet
}

/// The one place that owns the reveal drafts (固定收支, 拍小票 at the root or over 导入) and the shortcut waiting on
/// them. A draft counts as having changes only while `dirty` and neither saved nor leaving (its 不保存 accepted):
/// those two are only closing, and a shortcut then opens at once.
extension NavigationState {
    /// The draft that was asking went without its 不保存 (the ledger switched, the draft expired, 去设置, 导入 closed,
    /// a newer shortcut replaced it): the shortcut goes with it and is never opened unasked.
    fileprivate func dropOrphanedCapture() {
        func present(_ id: UUID) -> Bool { fixedFlowEditor?.id == id || receipt?.id == id || importReceipt?.id == id }
        if let owner = captureAwaitingDiscard?.owner, !present(owner) { captureAwaitingDiscard = nil }
        // A discarded draft taken away before its close spring ended (a lock, 导入 dismissed under its 拍小票): its
        // accepted shortcut opens now, or after unlocking (`RootView` opens `pendingQuickSheet` when it can).
        if let after = captureAfterLeave, !present(after.owner) { captureAfterLeave = nil; pendingQuickSheet = after.sheet }
    }

    /// The draft that must ask before a shortcut replaces it: the top one with unsaved changes.
    func captureOwner() -> UUID? {
        if let r = importReceipt, r.dirty, !r.saved, !r.leaving { return r.id }
        if let r = receipt, r.dirty, !r.saved, !r.leaving { return r.id }
        if let r = fixedFlowEditor, r.dirty, !r.saved, !r.leaving { return r.id }
        return nil
    }

    /// Writes the draft `id`'s flags wherever it is registered; a request that is not (any more) is left alone.
    func updateDraft(_ id: UUID, dirty: Bool? = nil, saved: Bool? = nil, leaving: Bool? = nil) {
        func apply<R: RevealDraft>(_ request: inout R?) {
            guard var value = request, value.id == id else { return }
            if let dirty { value.dirty = dirty }
            if let saved { value.saved = saved }
            if let leaving { value.leaving = leaving }
            if value != request { request = value }
        }
        apply(&fixedFlowEditor); apply(&receipt); apply(&importReceipt)
    }

    /// 不保存 on draft `owner`'s confirm, answering shortcut `token` (nil: the person's own close). Checks and marks in
    /// one step: false when a newer shortcut replaced `token` just before the tap, so the draft stays and asks about
    /// that one. Otherwise the draft is leaving, and the shortcut waiting on it (a newer one included, when the
    /// confirm was the person's own) belongs to it from now on, not to the confirm: it opens once the draft has gone,
    /// a lock in between included (`dropOrphanedCapture`).
    func leaveDraft(_ owner: UUID, answering token: UUID?) -> Bool {
        let pending = captureAwaitingDiscard.flatMap { $0.owner == owner ? $0 : nil }
        if let token, let pending, pending.id != token { return false }
        updateDraft(owner, leaving: true)
        if let pending { captureAwaitingDiscard = nil; captureAfterLeave = pending }
        return true
    }

    /// The closing draft `owner` is gone: what its accepted 不保存 opens now.
    func takeAfterLeave(_ owner: UUID) -> AppSheet? {
        guard let pending = captureAfterLeave, pending.owner == owner else { return nil }
        captureAfterLeave = nil
        return pending.sheet
    }

    /// Locking: drafts already saved or discarded were only closing, so they go now; a shortcut whose 不保存 was
    /// accepted waits for the unlock instead of going with them (`dropOrphanedCapture`).
    func removeClosingDrafts() {
        if let r = fixedFlowEditor, r.saved || r.leaving { fixedFlowEditor = nil }
        if let r = receipt, r.saved || r.leaving { receipt = nil }
    }

    /// 继续改 answering shortcut `token`: that shortcut is dropped; a newer one is not.
    func dropCapture(_ token: UUID?) {
        if let token, captureAwaitingDiscard?.id == token { captureAwaitingDiscard = nil }
    }

    /// After unlocking: a shortcut whose draft is still there with its changes asks again (the lock folded its
    /// confirm away); one whose draft went under the lock has already been dropped with it.
    func reissueCaptureAfterUnlock() {
        guard let pending = captureAwaitingDiscard else { return }
        captureAwaitingDiscard = captureOwner() == pending.owner ? PendingCapture(owner: pending.owner, sheet: pending.sheet) : nil
    }

    /// A ledger switch or restore: drafts and the shortcut waiting on them belong to the old ledger.
    func clearRevealDrafts() {
        captureAwaitingDiscard = nil; captureAfterLeave = nil
        fixedFlowEditor = nil; receipt = nil; importReceipt = nil
    }
}

/// 固定收支 and 拍小票 requests, as `NavigationState` coordinates them.
protocol RevealDraft: Equatable, Identifiable where ID == UUID {
    var dirty: Bool { get set }
    var saved: Bool { get set }
    var leaving: Bool { get set }
}
extension FixedFlowEditorRequest: RevealDraft {}
extension ReceiptRequest: RevealDraft {}
