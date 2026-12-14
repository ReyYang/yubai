import Foundation
import YubaiCore
import YubaiDesignSystem

/// Derived values read by views. Each reads the revision of its inputs, so a view
/// re-renders only when the value it uses can have changed.
extension LedgerState {
    var manualNotePurposes: [UUID: String] {
        _ = manualPurposesRevision
        if let cachedManualPurposes { return cachedManualPurposes }
        let value = EntryNotePresentation.manualPurposes(derivedSource.entries)
        cachedManualPurposes = value; return value
    }
    var savingsTotals: LedgerSavingsTotals {
        _ = ledgerRevision
        return presentationCache.savings(in: derivedSource, revision: sourceRevision)
    }
    struct AssessmentKey: Hashable {
        let amount: Int64; let title: String; let category: String?; let subcategory: String?
    }
    func purchaseAssessment(_ purchase: PurchaseJudgment) -> PurchaseAssessment {
        _ = ledgerRevision
        _ = funds
        let at = cachedFunds!.at
        let key = AssessmentKey(amount: purchase.amount, title: purchase.title, category: purchase.category, subcategory: purchase.subcategory)
        if let cached = cachedAssessments[key], cached.at == at { return cached.value }
        let value = Finance.assessPurchase(derivedSource, amount: purchase.amount, title: purchase.title, category: purchase.category, subcategory: purchase.subcategory)
        if cachedAssessments.count >= 32 { cachedAssessments.removeAll(keepingCapacity: true) }
        cachedAssessments[key] = (at, value); return value
    }
    var subscriptionCandidates: [SubscriptionCandidate] {
        _ = ledgerRevision
        return presentationCache.subscriptions(in: derivedSource, revision: sourceRevision)
    }
    var settingsSummary: LedgerSettingsSummary {
        _ = ledgerRevision
        return presentationCache.settings(in: derivedSource, revision: sourceRevision)
    }
    /// 快速记账's counts and cards, worked out once per ledger change and clock tick rather than on every render.
    struct QuickCaptureStats {
        let recent: Int, withoutOpening: Int, applePay: Int, siri: Int
        let cards: [QuickCapture.CardSummary]
    }
    var quickCaptureStats: QuickCaptureStats {
        _ = ledgerRevision
        let now = financialNow
        if let cached = cachedQuickStats, cached.revision == sourceRevision, cached.at == now { return cached.value }
        // One window for the headline and the rows, so 23 笔 is always the sum of the entrances.
        let recent = QuickCapture.recentEntries(in: derivedSource, now: now)
        let applePay = recent.filter { $0.source == QuickCapture.Entrance.applePay.rawValue }.count
        let value = QuickCaptureStats(recent: recent.count,
                                      withoutOpening: recent.filter { $0.quickCapture?.withoutOpeningApp == true }.count,
                                      applePay: applePay, siri: recent.count - applePay,
                                      cards: QuickCapture.cards(in: derivedSource, now: now))
        cachedQuickStats = (sourceRevision, now, value)
        return value
    }
    /// 商户记到哪个分类, read from the merchant memory once per ledger change.
    var merchantRules: [QuickMerchantRule] {
        _ = ledgerRevision
        if let cached = cachedMerchantRules, cached.revision == sourceRevision { return cached.value }
        let value = QuickMerchantRule.all(in: derivedSource)
        cachedMerchantRules = (sourceRevision, value)
        return value
    }
    func accountName(_ id: UUID?) -> String { accounts.first { $0.id == id }?.name ?? "未指定账户" }
    var freshLetter: ButlerCard? {
        _ = mutedTopics
        return cards.first { card in
            WeeklyLetter.isFresh(card, now: Dates.now) && !ButlerCards.isMuted(card.dedupeKey, in: derivedSource)
        }
    }
    var pendingOrganization: PendingImportOrganization {
        _ = pendingRevision
        return pendingOrganizationValue()
    }
    func pendingOrganizationValue() -> PendingImportOrganization {
        if let cachedPendingOrganization { return cachedPendingOrganization }
        let value = PendingImportOrganization(in: derivedSource); cachedPendingOrganization = value; return value
    }
    var nowSalaryCandidate: SalaryCandidate? {
        _ = salaryRevision
        return salaryValue()
    }
    func salaryValue() -> SalaryCandidate? {
        let day = Dates.day(Dates.now)
        if let cachedSalary, cachedSalary.day == day { return cachedSalary.value }
        let value = SalaryDetection.candidate(in: derivedSource); cachedSalary = (day, value); return value
    }
    var butlerVisibility: SavingCardVisibility.Snapshot {
        _ = visibilityRevision
        return visibilityValue()
    }
    func visibilityValue() -> SavingCardVisibility.Snapshot {
        let day = Dates.day(Dates.now), batches = visibilityBatches
        if let cached = cachedButlerVisibility, cached.revision == derivedRevision, cached.day == day, cached.batches == batches { return cached.value }
        let value = SavingCardVisibility.snapshot(in: derivedSource, organizingBatchIDs: batches, progress: progressValue(),
                                                 fallbackEntryCount: { question in
            self.cachedUnsortedGroups.snapshot(for: question.id, revision: self.sourceRevision, in: self.derivedSource)?.entryCount ?? 0
        })
        cachedButlerVisibility = (derivedRevision, day, batches, value); return value
    }
    func unsortedGroups(questionID: UUID) -> UnsortedGroupsSnapshot? {
        cachedUnsortedGroups.snapshot(for: questionID, revision: ledgerRevision, in: current)
    }
    func unsortedEntryCount(for question: ImportQuestion) -> Int {
        guard question.isFallback else { return 0 }
        return unsortedGroups(questionID: question.id)?.entryCount ?? 0
    }
    func unsortedChangeSet(questionID: UUID, groupID: String, use: UnsortedUse,
                          category: String?, otherAccount: UUID?, entryIDs: Set<UUID>? = nil,
                          purpose: String? = nil) -> ChangeSet? {
        cachedUnsortedGroups.changeSet(groupID: groupID, questionID: questionID, use: use,
                                      category: category, otherAccount: otherAccount, entryIDs: entryIDs,
                                      purpose: purpose, revision: ledgerRevision, in: current)
    }
    func unsortedChangeSet(questionID: UUID, groupIDs: Set<String>, use: UnsortedUse,
                          category: String?, otherAccount: UUID?) -> ChangeSet? {
        cachedUnsortedGroups.changeSet(groupIDs: groupIDs, questionID: questionID, use: use,
                                      category: category, otherAccount: otherAccount, revision: ledgerRevision, in: current)
    }
    var funds: Funds {
        _ = fundsRevision
        return fundsValue()
    }
    func fundsValue() -> Funds {
        let now = fixtureNow ?? Dates.now; let zone = TimeZone.current
        if let cached = cachedFunds, cached.zone == zone, now >= cached.at, now < cached.expires { return cached.value }
        let ledger = derivedSource; var expires = Dates.addDays(1, to: Dates.day(now))
        for entry in ledger.entries where entry.deletedAt == nil {
            if entry.date > now { expires = min(expires, entry.date) }
            if let date = entry.otherDate, date > now { expires = min(expires, date) }
        }
        for account in ledger.accounts {
            let stale = account.anchorDate.addingTimeInterval(14 * 86400)
            // Finance warns strictly AFTER 14 days. Expiring at equality
            // invalidates every read forever when a scripted clock is fixed.
            let boundary = Date(timeIntervalSinceReferenceDate: stale.timeIntervalSinceReferenceDate.nextUp)
            if boundary > now { expires = min(expires, boundary) }
        }
        let value = Finance.funds(ledger, now: now)
        cachedFunds = (value, now, expires, zone); return value
    }
    var restrainProgress: [RestrainProgress] {
        _ = progressRevision
        return progressValue()
    }
    func progressValue() -> [RestrainProgress] {
        if let cachedRestrainProgress { return cachedRestrainProgress }
        let value = RestrainProgress.current(ledger: derivedSource); cachedRestrainProgress = value; return value
    }
    // MARK: Round 45 derived values
    // Every slot is keyed on the funds cache's timestamp, so a value is recomputed once per ledger
    // change or per day, never while a view body is evaluated twice. Checkpoint
    // preparation also primes the worked exercise off-main.
    var homeBudgets: HomeBudgets {
        derived(homeBudgetsSlot) { HomeBudgets(in: $0, now: $1) }
    }

    var homeDailySpending: DailySpending {
        derived(homeDailySpendingSlot) { DailySpending(in: $0, period: Finance.spendableBreakdown($0, now: $1)) }
    }

    var billsAwaitingRecovery: Set<UUID> {
        derived(pendingRecoverySlot) { $0.billsAwaitingRecovery(now: $1) }
    }

    func homeBillList(filter: HomeBillFilter?, fixture: HomeFixture?) -> HomeBillList {
        if filter == nil, fixture == nil {
            return derived(homeBillListSlot) { HomeBillList(ledger: $0, now: $1, filter: nil) }
        }
        let at = financialNow
        let zone = TimeZone.current
        if let cached = cachedFilteredHomeBillList,
           cached.at == at, cached.zone == zone, cached.filter == filter, cached.fixture == fixture {
            return cached.value
        }
        let value = HomeBillList(ledger: derivedSource, now: at, filter: filter) { fixture?.shows($0) ?? true }
        cachedFilteredHomeBillList = (at, zone, filter, fixture, value)
        return value
    }

    var categoriesByKey: [CategoryLookupKey: YubaiCore.Category] {
        _ = ledgerRevision
        if let cachedCategoriesByKey { return cachedCategoriesByKey }
        let values = Dictionary(derivedSource.categories.map { category in
            (CategoryLookupKey(name: category.name, income: category.income), category)
        }, uniquingKeysWith: { first, _ in first })
        cachedCategoriesByKey = values
        return values
    }

    var overviewAssets: OverviewAssetsSnapshot {
        derived(overviewAssetsSlot) { OverviewAnalytics.assets(in: $0, now: $1) }
    }

    /// 待收回: loans by person, 待报销 and 待 AA. Read by 资产 and the 待收回 page.
    var pendingRecoveries: PendingRecoveries {
        derived(pendingRecoveriesSlot) { PendingRecoveries(in: $0, now: $1) }
    }

    /// Pending (due, unrecorded) repeating fixed-flow occurrences for 固定收支 and 首页 4B amber strip.
    var pendingFixedOccurrences: [FixedFlowOccurrence] {
        derived(pendingFixedSlot) { SettingsSummary.pendingFixedOccurrences(in: $0, now: $1) }
    }

    func overviewReview(selection: OverviewPeriodSelection) -> OverviewReviewSnapshot {
        let at = financialNow
        let zone = TimeZone.current
        if cachedOverviewReviews?.at != at || cachedOverviewReviews?.zone != zone {
            cachedOverviewReviews = (at, zone, [:])
        }
        if let cached = cachedOverviewReviews?.values[selection] { return cached }
        let value = OverviewAnalytics.review(in: derivedSource, selection: selection, now: at)
        if cachedOverviewReviews?.values.count == 8, let key = cachedOverviewReviews?.values.keys.first {
            cachedOverviewReviews?.values.removeValue(forKey: key)
        }
        cachedOverviewReviews?.values[selection] = value
        return value
    }

    func derived<Value>(_ slot: TimedSlot<Value>, _ compute: (Ledger, Date) -> Value) -> Value {
        _ = timeRevision
        _ = fundsValue()
        let at = cachedFunds?.at ?? Dates.now
        let source = derivedSource
        return slot.value(at: at) { compute(source, at) }
    }
    var homeTasks: [HomeTask] {
        _ = visibilityRevision
        let batches = organizingBatchIDs
        return derived(homeTasksSlot) { HomeButler.queue($0, now: $1, organizingBatchIDs: batches) }
    }
    var butlerSaved: Int64 { derived(butlerSavedSlot) { ButlerSavings.total($0, now: $1) } }
    var homeHero: HomeHero { derived(homeHeroSlot) { HomeHero.make($0, now: $1) } }
    var homeSaving: HomeSavingCard { derived(homeSavingSlot) { HomeSavingCard.make($0, now: $1) } }
    var dailyReceipt: DailyReceipt { derived(dailyReceiptSlot) { DailyReceipt.make($0, now: $1) } }
    var salaryPromptDue: Bool { derived(salaryPromptSlot) { FirstUse.salaryPromptDue($0, now: $1) } }
    /// 算式页与首页使用同一周期结果（`Finance.formula`）。
    var formula: SpendableBreakdown { derived(formulaSlot) { Finance.formula($0, now: $1) } }
    func butlerWatchFact(_ suggestion: ButlerSuggestion) -> ButlerWatchFact? {
        let at = financialNow
        if let cachedWatchFact, cachedWatchFact.revision == ledgerRevision, cachedWatchFact.at == at, cachedWatchFact.id == suggestion.id { return cachedWatchFact.value }
        let value = ButlerSuggestions.watchFact(suggestion, in: derivedSource, now: at)
        cachedWatchFact = (ledgerRevision, at, suggestion.id, value)
        return value
    }
    /// 存钱页：存下的总额与最近进出。
    var reserve: ReserveOverview { derived(reserveSlot) { Reserve.overview($0, now: $1) } }
    var financialNow: Date { _ = timeRevision; _ = fundsValue(); return cachedFunds?.at ?? Dates.now }
    /// 发薪日到了或晚了、还没确认到账。
    var paydayDue: Payday.Due? { derived(paydaySlot) { Payday.due(in: $0, now: $1) } }
    /// 几天没记。
    var recordGap: Reconciliation.Gap? { derived(gapSlot) { Reconciliation.gap(in: $0, now: $1) } }
    /// 上期结余自动存好后的通知。
    /// 还能花低于零时的超支；没超支为 `nil`。
    var overspend: Overspend.Options? { derived(overspendSlot) { Overspend.options($0, now: $1) } }

    // MARK: 今天先不问
    func snoozeStorageKey(_ key: String, forever: Bool) -> String {
        "yubai.snooze." + derivedSource.id.uuidString + "." + (forever ? "-" : Dates.text(Dates.now)) + "." + key
    }
    /// 记在本机，不进账本。默认只到今天结束；`forever` 用于「这段空档不再提」这类按内容记住的。
    func snooze(_ key: String, forever: Bool = false) {
        UserDefaults.standard.set(true, forKey: snoozeStorageKey(key, forever: forever))
        snoozeRevision &+= 1
    }
    func isSnoozed(_ key: String, forever: Bool = false) -> Bool {
        _ = snoozeRevision
        return UserDefaults.standard.bool(forKey: snoozeStorageKey(key, forever: forever))
    }

    var fixedFlowMonth: FixedFlowMonth {
        _ = ledgerRevision
        if let cachedFixedMonth { return cachedFixedMonth }
        let now = financialNow
        let value = FixedFlows.month(containing: now, in: derivedSource, asOf: now); cachedFixedMonth = value; return value
    }
    var entriesByID: [UUID: Entry] {
        _ = ledgerRevision
        if let cachedEntriesByID { return cachedEntriesByID }
        let value = Dictionary(uniqueKeysWithValues: derivedSource.entries.map { ($0.id, $0) })
        cachedEntriesByID = value; return value
    }
    func accountEntries(_ id: UUID) -> [Entry] {
        _ = ledgerRevision
        if let cached = cachedAccountEntries[id] { return cached }
        let value = Array(sortedEntries.lazy.filter { $0.deletedAt == nil && ($0.accountID == id || $0.otherAccountID == id) }.prefix(100))
        cachedAccountEntries[id] = value; return value
    }
    func balance(_ account: Account, at: Date? = nil) -> Int64 {
        _ = ledgerRevision
        // Default balances share the funds cache's expiry (future posting dates).
        let moment = at ?? { _ = funds; return cachedFunds!.at }()
        if let cached = cachedBalances[account.id], cached.at == moment { return cached.value }
        let value = Finance.balance(account, in: derivedSource, at: moment)
        cachedBalances[account.id] = (moment, value); return value
    }
    var sortedEntries: [Entry] {
        _ = entriesRevision
        return sortedEntriesValue()
    }
    func sortedEntriesValue() -> [Entry] {
        let zone = TimeZone.current
        if let cachedEntries, cachedEntriesZone == zone { return cachedEntries }
        if cachedEntries != nil { cachedAccountEntries = [:] }
        let rows = EntryOrder.newestFirst(derivedSource.entries)
        cachedEntries = rows; cachedEntriesZone = zone; return rows
    }
    func entryTimeline(month: Date, search: String, filter: EntryTimeline.Filter, allMonths: Bool = false) -> EntryTimeline.Snapshot {
        _ = entryTimelineRevision
        return entryTimelineValue(month: month, search: search, filter: filter, allMonths: allMonths)
    }
    func entryTimelineValue(month: Date, search: String, filter: EntryTimeline.Filter, allMonths: Bool = false) -> EntryTimeline.Snapshot {
        let calendar = Dates.calendar
        if let cached = cachedEntryTimeline, (allMonths || cached.month == month), cached.search == search, cached.filter == filter, cached.allMonths == allMonths, cached.calendar == calendar { return cached.value }
        let value = EntryTimeline.snapshot(sortedEntries: sortedEntriesValue(), ledger: derivedSource, month: month, search: search, filter: filter, calendar: calendar, allMonths: allMonths)
        cachedEntryTimeline = (month, search, filter, allMonths, calendar, value)
        return value
    }
}
