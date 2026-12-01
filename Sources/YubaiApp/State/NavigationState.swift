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
    var sheet: AppSheet?
    var sheetSource: String?
    var settingsSheet: SettingsSheet?
    var pendingQuickSheet: AppSheet?
    var pendingSavingPage = false
    var pendingOpenURL: URL?
    var importedURL: URL?
    /// Drafts the settings pages keep while their sheets come and go.
    var subscriptionDraft = SubscriptionDraft()
    var onboarding = OnboardingDraft()

    // MARK: Messages
    var error: String?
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
