import SwiftUI
import Observation
import YubaiCore
import YubaiDesignSystem

/// 组合根：持有各块状态，负责它们之间的协调（换账本、回到首页、打开问余白），自己不存业务状态。
/// 视图读具体的那块（`store.ledger.funds`、`store.navigation.toast`），只在那块变了时重算。
@MainActor @Observable final class AppStore {
    static let shared = AppStore()
    let overviewFixture: OverviewFixture?
    let settingsFixture = SettingsFixture.current
    let redrawFixture = RedrawFixture.current
    var isDesignFixture: Bool { HomeFixture.current != nil || overviewFixture != nil || settingsFixture != nil || redrawFixture != nil }

    let ledger: LedgerState
    let sync: SyncState
    let navigation = NavigationState()
    let entry = EntrySession()
    let overview = OverviewState()
    let organizer = ImportOrganizationState()
    let ask = AskController()
    let selection = BillSelectionState()

    private static func fixtureNow(_ overviewFixture: OverviewFixture?) -> Date? {
        overviewFixture?.now ?? SettingsFixture.current?.now ?? HomeFixture.current?.now ?? RedrawFixture.current?.now
    }
    private static var onboardingFixture: Bool {
        if case .onboard = SettingsFixture.current { return true }
        return false
    }

    init(overviewFixture: OverviewFixture? = OverviewFixture.current) {
        self.overviewFixture = overviewFixture
        #if DEBUG && os(iOS) && targetEnvironment(simulator)
        UITestStallWatchdog.startIfRequested()
        #endif
        let args = ProcessInfo.processInfo.arguments
        let directory: URL
        if let i = args.firstIndex(of: "--test-ledger"), args.indices.contains(i + 1), UUID(uuidString: args[i+1]) != nil { directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("YubaiUITests/" + args[i+1], isDirectory: true) }
        else if let i = args.firstIndex(of: "--data-directory"), args.indices.contains(i + 1) { directory = URL(fileURLWithPath: args[i+1], isDirectory: true) }
        else if let path = ProcessInfo.processInfo.environment["YUBAI_DATA_DIR"] { directory = URL(fileURLWithPath: path, isDirectory: true) }
        else { directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("app.yubai.personal", isDirectory: true) }
        sync = SyncState(localRepository: LedgerRepository(directory: directory),
                         syncAllowed: overviewFixture == nil && !args.contains("--test-ledger") && !args.contains("--data-directory") && ProcessInfo.processInfo.environment["YUBAI_DATA_DIR"] == nil)
        ledger = LedgerState(fixtureNow: Self.fixtureNow(overviewFixture), onboardingFixture: Self.onboardingFixture)
        // The last bill's type and account are remembered on this device only for the person's own ledger.
        entry.habitDefaults = sync.syncAllowed && !isDesignFixture ? .standard : nil
        #if DEBUG
        if EntryFixture.launchMode != nil { entry.habitDefaults = nil }
        // Fixture previews are isolated from the user's ledger and sync.
        if EntryFixture.launchMode != nil { return }
        if let overviewFixture {
            let seed = overviewFixture.makeSeed()
            navigation.destination = .insights
            overview.segment = seed.segment
            navigation.tabRouteRequest = seed.route
            overview.reviewPeriodSheet = seed.periodSheet
            overview.accountValuationTarget = seed.valuation
            overview.accountValuationInitial = seed.valuationAmount
            ledger.loadingLedger = false
            install(seed.ledger)
            return
        }
        if let redrawFixture {
            let seed = redrawFixture.makeLedger()
            ledger.loadingLedger = false
            install(seed.ledger)
            if redrawFixture.isLock {
                ledger.locked = true
                navigation.lockFeedback = redrawFixture.lockFeedback
                navigation.lockBiometry = redrawFixture.lockBiometry
            } else if redrawFixture == .restore || redrawFixture.isVersions {
                ledger.loadFailure = RedrawFixture.unreadableReason
            } else if redrawFixture.isRecurring {
                navigation.fixtureRoutes = [.settings, .recurring]
            } else if redrawFixture.isTriage {
                navigation.tabRouteRequest = .triage(seed.triage)
            } else if redrawFixture.revealsLive {
                let navigation = navigation
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    if redrawFixture == .receiptReveal { navigation.receipt = ReceiptRequest(imageData: nil) }
                    else { navigation.fixedFlowEditor = FixedFlowEditorRequest(planID: nil) }
                }
            } else if redrawFixture.isReceipt {
                navigation.receipt = ReceiptRequest(imageData: nil)
            } else if redrawFixture.opensPlanEditor {
                navigation.fixedFlowEditor = FixedFlowEditorRequest(planID: redrawFixture.editsPlan ? RedrawFixture.editedPlanID : nil)
            }
            return
        }
        if let settingsFixture {
            let seed = settingsFixture.makeSeed()
            navigation.fixtureRoutes = seed.route
            navigation.settingsSheet = seed.sheet
            if let draft = seed.onboarding { navigation.onboarding = draft }
            ledger.loadingLedger = false
            install(seed.ledger)
            return
        }
        if let fixture = HomeFixture.current {
            var seed = fixture.makeLedger()
            let askMessages = AskFixture.current?.seed(&seed.ledger, now: fixture.now)
            // In init the ledger's id change resets nothing, so the seeded conversation stays.
            if let askFixture = AskFixture.current, let askMessages {
                ask.seed(askMessages)
                if askFixture.opensSheet { ask.request = AskRequest() }
            }
            ledger.loadingLedger = false
            navigation.billCardID = seed.billID
            navigation.tabRouteRequest = fixture.initialRoute
            install(seed.ledger)
            return
        }
        #endif
        // Keep startup file discovery, fixture encoding, migrations and recovery
        // pruning on the same worker as subsequent disk writes.
        let repository = sync.localRepository
        let read = ledger.ledgerWriter.submit(invalidatingOnFailure: false) {
            CloudNetworking.clearLegacyCache()
            #if DEBUG && targetEnvironment(simulator)
            try UITestSupport.prepare(repository)
            #endif
            let ledger = try repository.load()
            _ = BrandIcons.catalog
            return ledger
        }
        ledger.loadTask = Task { @MainActor in
            defer {
                ledger.loadingLedger = false
                ledger.loadTask = nil
                #if os(iOS)
                if let url = navigation.pendingOpenURL, url.scheme?.lowercased() == "yubai" {
                    navigation.pendingOpenURL = nil
                    handleCaptureURL(url)
                }
                #endif
            }
            do {
                setLedger(try await read.value)
                ledger.locked = lockActive
                if ledger.current.preferences.lockEnabled && !ledger.locked { navigation.toast = Self.noPasscodeNotice }
                #if DEBUG && targetEnvironment(simulator)
                if UITestSupport.script == "v46-busy" {
                    organizer.organizingPendingImports = true
                    organizer.progress = ImportOrganizationProgress(completed: 120, total: 214)
                }
                #endif
            } catch { ledger.loadFailure = error.localizedDescription }
            ledger.invalidateDerived()
            ask.questionsLedgerID = ledger.current.id
        }
        #if os(iOS)
        CaptureNotifications.register()
        #endif
    }

    #if DEBUG
    /// Unit tests: a store over `ledger` that writes only into `directory`, never the person's data or iCloud.
    init(testing ledger: Ledger, directory: URL) {
        overviewFixture = nil
        sync = SyncState(localRepository: LedgerRepository(directory: directory), syncAllowed: false)
        self.ledger = LedgerState(fixtureNow: Self.fixtureNow(nil), onboardingFixture: Self.onboardingFixture)
        self.ledger.loadingLedger = false
        install(ledger)
    }
    #endif

    func waitForLedger() async { await ledger.loadTask?.value }

    // MARK: Coordination
    /// Startup and fixtures: install a ledger with no cross-object effects.
    private func install(_ next: Ledger) {
        ledger.install(next)
        ask.questionsLedgerID = next.id
        entry.ledgerID = next.id
    }
    /// Every later ledger change. A different ledger ends the conversation, the delete bar and
    /// the pushed pages; the long-press menu never outlives its bill.
    func setLedger(_ next: Ledger) {
        let previous = ledger.current
        if previous.id != next.id {
            ask.reset(); ask.request = nil; navigation.billUndo = nil
            resetRootNavigation()
        }
        let changed = ledger.replace(with: next)
        ask.questionsLedgerID = ledger.current.id
        entry.ledgerID = ledger.current.id
        if changed, let id = navigation.billMenu?.entryID,
           !next.entries.contains(where: { $0.id == id && $0.deletedAt == nil }) {
            navigation.billMenu = nil
        }
    }
    func resetRootNavigation() {
        navigation.resetRoot()
        overview.reset()
        entry.reset()
        selection.end()
    }
    /// The batches being organized feed the home tasks; the ledger state holds the only copy.
    func setOrganizingBatches(_ ids: Set<UUID>) {
        ledger.setOrganizingBatches(ids)
    }
    func openAsk(_ text: String = "", send: Bool = false) {
        guard !ledger.locked else { return }
        ask.request = AskRequest(text: text, send: send)
    }
    // Read the target first so a closed sheet never observes the account list.
    var accountBeingValued: Account? { overview.accountValuationTarget == nil ? nil : overview.accountBeingValued(in: ledger.accounts) }
    var showsOverviewOverlay: Bool { overview.reviewPeriodSheet != nil || accountBeingValued != nil || navigation.settingsSheet != nil }

    func openAccountValuation(_ target: AccountValuationTarget) {
        guard ledger.accounts.contains(where: {
            $0.id == target.accountID && !$0.archived && ($0.kind == .investment) == target.isInvestment
        }) else {
            navigation.error = "这个账户已归档或不存在。"
            return
        }
        navigation.sheetSource = nil
        navigation.sheet = nil
        overview.accountValuationInitial = nil
        overview.accountValuationTarget = target
    }

    func openBalanceReconciliation() {
        let cash = ledger.current.visibleAccounts.filter { !$0.archived && ($0.kind == .cash || $0.kind == .bank) }
        if cash.count == 1, let account = cash.first {
            openAccountValuation(.reconcile(account.id))
        } else {
            navigation.sheetSource = nil
            navigation.sheet = nil
            navigation.tabRouteRequest = .assets
        }
    }
}
