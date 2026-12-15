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
    /// A sheet that goes takes the draft pages pushed inside it (导入's 拍小票).
    var sheet: AppSheet? { didSet { dropDrafts(outside: sheet?.id) } }
    var sheetSource: String?
    var settingsSheet: SettingsSheet?
    /// Draft pages (`ActiveDraftGuard`), oldest first: the last one with changes is the one a shortcut asks.
    var drafts: [ActiveDraft] = [] { didSet { dropOrphanedCapture() } }
    /// A shortcut held back while the loading, the lock, or a discarded draft's page was in the way: opens as soon as
    /// it can (`RootView`). A newer shortcut replaces it.
    var queuedCapture: CaptureRequest?
    /// A shortcut waiting while the draft page `owner` asks whether to drop its changes.
    var captureAwaitingDiscard: PendingCapture?
    var pendingSavingPage = false
    var pendingOpenURL: URL?
    var importedURL: URL?
    /// Drafts the settings pages keep while their sheets come and go.
    var onboarding = OnboardingDraft()

    // MARK: Messages
    var error: String?
    /// The lock screen's amber bar after an unlock that did not work.
    var lockFeedback: LockFeedback?
    /// 恢复版本's confirm sheet: which version and how its restore is going. Kept here, not in the page, so the
    /// page going away loses neither a restore in flight nor its failure.
    var versionRestore: VersionRestoreState?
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
        clearDrafts()
        navigationRevision &+= 1
    }
}

/// A failure that loses nothing and needs no permission: the reason, and where to fix it when there is one place.
struct WarningBar: Equatable, Identifiable {
    enum Action: Equatable {
        case storage
        case backupPassword
        var title: String {
            switch self {
            case .storage: "看存储空间"
            case .backupPassword: "设密码"
            }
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
