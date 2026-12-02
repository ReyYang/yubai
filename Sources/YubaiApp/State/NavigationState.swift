import Foundation
import Observation
import YubaiCore

/// 导航与呈现：在哪个标签页、哪张 sheet、提示条、撤销条、错误，以及根页面的路由和滚动请求。
/// 只由 AppStore 和视图的动作改；不读账本。
@MainActor @Observable final class NavigationState {
    var destination: Destination = .ledger
    private(set) var navigationRevision: UInt64 = 0
    var tabRouteRequest: TabRoute?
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
    var pendingSavingPage = false
    var pendingOpenURL: URL?
    var importedURL: URL?
    /// Drafts the settings pages keep while their sheets come and go.
    var subscriptionDraft = SubscriptionDraft()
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
        billCardID = nil
        unsortedUndo = nil; unsortedUndoRestoration = nil
        #if os(iOS)
        if pagingLocked { pagingLocked = false }
        #endif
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

/// A shortcut waiting on a draft's discard confirm. Each one has its own `id`: the confirm follows this request,
/// never a flag an earlier one left behind.
struct PendingCapture {
    let id = UUID()
    /// The request whose sheet asks: the top one with changes.
    let owner: UUID
    let sheet: AppSheet
}

extension NavigationState {
    /// The draft that was asking went without its 不保存 resuming the shortcut (the ledger switched, the draft
    /// expired, 去设置, 导入 closed): the shortcut goes with it, so no later 不保存 opens it out of the blue.
    fileprivate func dropOrphanedCapture() {
        guard let owner = captureAwaitingDiscard?.owner,
              fixedFlowEditor?.id != owner, receipt?.id != owner, importReceipt?.id != owner else { return }
        captureAwaitingDiscard = nil
    }

    /// 不保存 on the owner's confirm: the shortcut it held, taken before the sheet closes (closing drops it).
    func takeCapture(for owner: UUID) -> AppSheet? {
        guard let pending = captureAwaitingDiscard, pending.owner == owner else { return nil }
        captureAwaitingDiscard = nil
        return pending.sheet
    }

    /// The owner's confirm went (继续改): the shortcut is dropped.
    func dropCapture(for owner: UUID) {
        if captureAwaitingDiscard?.owner == owner { captureAwaitingDiscard = nil }
    }

    /// The draft that must ask before `next` replaces it: the top request with unsaved changes. One that saved
    /// is only closing, so it does not count.
    func captureOwner() -> UUID? {
        if let r = importReceipt, r.dirty, !r.saved { return r.id }
        if let r = receipt, r.dirty, !r.saved { return r.id }
        if let r = fixedFlowEditor, r.dirty, !r.saved { return r.id }
        return nil
    }
}
