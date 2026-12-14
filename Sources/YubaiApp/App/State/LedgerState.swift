import Foundation
import Observation
import YubaiCore
import YubaiDesignSystem
import YubaiWidgetSupport

/// 账本数据：当前账本、它的切片、派生值缓存，以及加载、锁定、写盘、撤销这些账本级状态。
/// 只由 AppStore（和它的 extension）改；视图只读。切片和各 revision 让视图只在自己读的那块变了时重算。
@MainActor @Observable final class LedgerState {
    /// The clock a design fixture pins; nil for a real ledger.
    @ObservationIgnored let fixtureNow: Date?
    /// The onboarding settings fixture always shows onboarding.
    @ObservationIgnored let onboardingFixture: Bool
    init(fixtureNow: Date?, onboardingFixture: Bool) {
        self.fixtureNow = fixtureNow
        self.onboardingFixture = onboardingFixture
    }
    private(set) var ledger = Ledger()
    var current: Ledger { ledger }
    // These slices never register access to ledger when a view reads them.
    private(set) var preferences = Preferences()
    private(set) var accounts: [Account] = []
    private(set) var cards: [ButlerCard] = []
    private(set) var profile = SpendingProfile()
    private(set) var plans: [Plan] = []
    private(set) var rents: [Rent] = []
    private(set) var imports: [ImportBatch] = []
    private(set) var lastRecordedEntry: Entry?
    private(set) var mutedTopics: [String] = []
    private(set) var categoryAliases: [String: String] = [:]
    func resolveCategory(_ category: String, income: Bool) -> String {
        _ = categoryAliases
        return derivedSource.resolveCategory(category, income: income)
    }
    func subcategoryBreakdown(category: String, income: Bool, during interval: DateInterval) -> [Breakdown] {
        _ = ledgerRevision
        return presentationCache.subcategoryBreakdown(in: derivedSource, category: category, income: income, during: interval, revision: sourceRevision)
    }
    func evidenceEntries(_ ids: Set<UUID>, activeOnly: Bool = false) -> [Entry] {
        // Resolve only the requested IDs, retaining sortedEntries' stable order
        // for equal dates (including deleted rows where the caller allowed them).
        _ = ledgerRevision
        return presentationCache.evidenceEntries(in: derivedSource, ids: ids, activeOnly: activeOnly, revision: sourceRevision)
    }
    @ObservationIgnored var derivedSource = Ledger()
    @ObservationIgnored var sourceRevision: UInt64 = 0
    @ObservationIgnored var preparedDerived: LedgerDerivedSnapshot?
    @ObservationIgnored var preparedPending: PendingImportOrganization?
    @ObservationIgnored var preparedSalary: (day: Date, value: SalaryCandidate?)?
    var fundsRevision = 0
    var entriesRevision = 0
    var manualPurposesRevision = 0
    var entryTimelineRevision = 0
    var pendingRevision = 0
    var visibilityRevision = 0
    var progressRevision = 0
    var salaryRevision = 0
    @ObservationIgnored var visibilityBatches: Set<UUID> = []
    @ObservationIgnored var presentationCache = LedgerPresentationCache()
    @ObservationIgnored var cachedManualPurposes: [UUID: String]?
    @ObservationIgnored var derivedRevision = 0
    private(set) var ledgerRevision: UInt64 = 0
    // Cache writes during rendering are unobserved; the revisions notify readers when their inputs change.
    @ObservationIgnored var cachedFunds: (value: Funds, at: Date, expires: Date, zone: TimeZone)?
    @ObservationIgnored var cachedEntries: [Entry]?
    /// `EntryOrder` groups by day in this zone; another zone re-sorts.
    @ObservationIgnored var cachedEntriesZone: TimeZone?
    struct CategoryLookupKey: Hashable {
        let name: String
        let income: Bool
    }

    @ObservationIgnored var cachedFilteredHomeBillList: (
        at: Date, zone: TimeZone, filter: HomeBillFilter?, fixture: HomeFixture?, value: HomeBillList
    )?
    @ObservationIgnored var cachedOverviewReviews: (
        at: Date, zone: TimeZone, values: [OverviewPeriodSelection: OverviewReviewSnapshot]
    )?
    @ObservationIgnored var cachedCategoriesByKey: [CategoryLookupKey: YubaiCore.Category]?
    @ObservationIgnored var cachedEntriesByID: [UUID: Entry]?
    @ObservationIgnored var cachedAccountEntries: [UUID: [Entry]] = [:]
    @ObservationIgnored var cachedBalances: [UUID: (at: Date, value: Int64)] = [:]
    @ObservationIgnored var cachedFixedMonth: FixedFlowMonth?
    @ObservationIgnored var cachedRestrainProgress: [RestrainProgress]?
    @ObservationIgnored var cachedEntryTimeline: (month: Date, search: String, filter: EntryTimeline.Filter, allMonths: Bool, calendar: Calendar, value: EntryTimeline.Snapshot)?
    @ObservationIgnored var cachedPendingOrganization: PendingImportOrganization?
    @ObservationIgnored var cachedSalary: (day: Date, value: SalaryCandidate?)?
    @ObservationIgnored var cachedAssessments: [AssessmentKey: (at: Date, value: PurchaseAssessment)] = [:]
    @ObservationIgnored var cachedQuickStats: (revision: UInt64, at: Date, value: QuickCaptureStats)?
    @ObservationIgnored var cachedMerchantRules: (revision: UInt64, value: [QuickMerchantRule])?
    @ObservationIgnored var cachedButlerVisibility: (revision: Int, day: Date, batches: Set<UUID>, value: SavingCardVisibility.Snapshot)?
    @ObservationIgnored var cachedUnsortedGroups = UnsortedGroupsCache()
    let homeBudgetsSlot = TimedSlot<HomeBudgets>()
    let homeDailySpendingSlot = TimedSlot<DailySpending>()
    let pendingRecoverySlot = TimedSlot<Set<UUID>>()
    let homeBillListSlot = TimedSlot<HomeBillList>()
    let overviewAssetsSlot = TimedSlot<OverviewAssetsSnapshot>()
    let pendingRecoveriesSlot = TimedSlot<PendingRecoveries>()
    let pendingFixedSlot = TimedSlot<[FixedFlowOccurrence]>()
    let homeTasksSlot = TimedSlot<[HomeTask]>()
    let butlerSavedSlot = TimedSlot<Int64>()
    let homeHeroSlot = TimedSlot<HomeHero>()
    let homeSavingSlot = TimedSlot<HomeSavingCard>()
    let dailyReceiptSlot = TimedSlot<DailyReceipt>()
    let salaryPromptSlot = TimedSlot<Bool>()
    let formulaSlot = TimedSlot<SpendableBreakdown>()
    @ObservationIgnored var cachedWatchFact: (revision: UInt64, at: Date, id: UUID, value: ButlerWatchFact?)?
    let reserveSlot = TimedSlot<ReserveOverview>()
    let paydaySlot = TimedSlot<Payday.Due?>()
    let gapSlot = TimedSlot<Reconciliation.Gap?>()
    let overspendSlot = TimedSlot<Overspend.Options?>()
    var timeRevision = 0
    var snoozeRevision = 0

    // MARK: Loading, lock and disk
    let ledgerWriter = LedgerWriteQueue()
    @ObservationIgnored var persistenceTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var persistenceEpoch: UInt64 = 0
    @ObservationIgnored var lastUploadedPersistenceRevision: UInt64 = 0
    var recoveringWriteFailure = false
    var storageBusy = false
    var loadingLedger = true
    @ObservationIgnored var loadTask: Task<Void, Never>?
    var loadFailure: String?
    var locked = false
    /// The whole-ledger snapshot 撤销 returns to, and the change it undoes.
    var undoLedger: Ledger?
    var undoLabel: String?
    func clearUndo() { undoLedger = nil; undoLabel = nil }

    /// A new ledger: nothing recorded and no account yet.
    var needsOnboarding: Bool {
        if onboardingFixture { return true }
        // Settled ledgers stop at the first check and never observe entries.
        guard !preferences.onboardingComplete, accounts.isEmpty else { return false }
        return current.entries.isEmpty
    }

    // MARK: Replacing the ledger
    /// Swap in `next`; derived values are rebuilt when it differs. Cross-object effects
    /// (navigation reset on a new ledger id, the bill menu) belong to `AppStore.setLedger`.
    @discardableResult func replace(with next: Ledger) -> Bool {
        let changed = ledger != next
        ledger = next
        if changed { invalidateDerived() }
        return changed
    }
    /// Startup and fixtures: install a ledger and always rebuild derived values.
    func install(_ next: Ledger) {
        ledger = next
        invalidateDerived()
    }
    /// A checkpoint computed off-main seeds the caches its ledger replaces.
    func prepare(derived: LedgerDerivedSnapshot, pending: PendingImportOrganization, salary: SalaryCandidate?, day: Date) {
        preparedDerived = derived; preparedPending = pending; preparedSalary = (day, salary)
    }
    /// Which import batches are being organized: input to the home tasks and saving cards.
    private(set) var organizingBatchIDs: Set<UUID> = []
    func setOrganizingBatches(_ ids: Set<UUID>) {
        guard organizingBatchIDs != ids else { return }
        organizingBatchIDs = ids
        refreshVisibility()
    }

    func invalidateDerived() {
        cachedCategoriesByKey = nil
        // Here rather than in `ledger`'s didSet: fixtures set the ledger in init, where didSet does not run.
        CategoryIcons.configure(ledger.categories)
        let previousEntries = derivedSource.entries
        derivedSource = ledger
        if preferences != ledger.preferences { preferences = ledger.preferences }
        if accounts != ledger.accounts { accounts = ledger.accounts }
        if cards != ledger.cards { cards = ledger.cards }
        if profile != ledger.profile { profile = ledger.profile }
        if plans != ledger.plans { plans = ledger.plans }
        if rents != ledger.rents { rents = ledger.rents }
        if imports != ledger.imports { imports = ledger.imports }
        if mutedTopics != ledger.mutedTopics { mutedTopics = ledger.mutedTopics }
        if categoryAliases != ledger.categoryAliases { categoryAliases = ledger.categoryAliases }
        sourceRevision &+= 1
        ledgerRevision = sourceRevision
        let oldTimeline = cachedEntryTimeline
        if previousEntries != ledger.entries {
            let last = ledger.entries.filter { $0.deletedAt == nil }.max {
                let a = $0.recordedAt ?? $0.date, b = $1.recordedAt ?? $1.date
                return a == b ? $0.id.uuidString < $1.id.uuidString : a < b
            }
            if lastRecordedEntry != last { lastRecordedEntry = last }
            let oldEntries = cachedEntries, oldPurposes = cachedManualPurposes
            cachedEntries = preparedDerived?.entries
            cachedEntriesZone = preparedDerived?.zone
            cachedEntriesByID = preparedDerived?.entriesByID
            cachedAccountEntries = [:]; cachedManualPurposes = nil
            if let oldEntries, sortedEntriesValue() != oldEntries { entriesRevision &+= 1 }
            if let oldPurposes {
                let next = EntryNotePresentation.manualPurposes(derivedSource.entries)
                cachedManualPurposes = next
                if oldPurposes != next { manualPurposesRevision &+= 1 }
            }
        }
        cachedEntryTimeline = nil
        if let oldTimeline {
            let next = entryTimelineValue(month: oldTimeline.month, search: oldTimeline.search, filter: oldTimeline.filter, allMonths: oldTimeline.allMonths)
            if next != oldTimeline.value { entryTimelineRevision &+= 1 }
        }
        let oldPending = cachedPendingOrganization
        cachedPendingOrganization = preparedPending
        if let oldPending, pendingOrganizationValue() != oldPending { pendingRevision &+= 1 }
        refreshTimeDerived()
        preparedDerived = nil; preparedPending = nil; preparedSalary = nil
    }
    func refreshTimeDerived() {
        homeBudgetsSlot.clear()
        homeDailySpendingSlot.clear()
        pendingRecoverySlot.clear()
        homeBillListSlot.clear()
        overviewAssetsSlot.clear()
        pendingRecoveriesSlot.clear()
        pendingFixedSlot.clear()
        cachedFilteredHomeBillList = nil
        cachedOverviewReviews = nil
        let oldFunds = cachedFunds?.value
        let oldProgress = cachedRestrainProgress, oldSalary = cachedSalary
        let oldVisibility = cachedButlerVisibility?.value
        cachedFunds = preparedDerived.map { ($0.funds, $0.at, $0.expires, $0.zone) }
        cachedBalances = [:]; cachedAssessments = [:]; cachedFixedMonth = preparedDerived?.fixedMonth
        cachedRestrainProgress = preparedDerived?.progress; cachedSalary = preparedSalary
        if let preparedDerived {
            formulaSlot.prime(at: preparedDerived.at, preparedDerived.formula)
        } else { formulaSlot.clear() }
        reserveSlot.clear(); paydaySlot.clear(); gapSlot.clear()
        overspendSlot.clear(); homeTasksSlot.clear(); butlerSavedSlot.clear()
        homeHeroSlot.clear(); homeSavingSlot.clear(); dailyReceiptSlot.clear(); salaryPromptSlot.clear()
        timeRevision &+= 1
        derivedRevision &+= 1
        cachedButlerVisibility = nil
        if let preparedDerived, preparedDerived.organizingBatchIDs == visibilityBatches {
            cachedButlerVisibility = (derivedRevision, Dates.day(preparedDerived.at), visibilityBatches, preparedDerived.visibility)
        }
        if let oldFunds, fundsValue() != oldFunds { fundsRevision &+= 1 }
        if let oldProgress, progressValue() != oldProgress { progressRevision &+= 1 }
        if let oldSalary, salaryValue() != oldSalary.value { salaryRevision &+= 1 }
        if let oldVisibility, visibilityValue() != oldVisibility { visibilityRevision &+= 1 }
        CaptureSnapshotBridge.publish(ledger)
    }
    func refreshVisibility() {
        homeTasksSlot.clear()
        visibilityBatches = organizingBatchIDs
        let previous = cachedButlerVisibility?.value
        cachedButlerVisibility = nil
        if let previous, visibilityValue() != previous { visibilityRevision &+= 1 }
    }
}
