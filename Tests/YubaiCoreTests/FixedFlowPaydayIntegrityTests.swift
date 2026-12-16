import XCTest
@testable import YubaiCore

/// YHU-37: fixed flows that match too widely, payday closes that cannot be undone, 自动扣款 that comes back
/// after a delete, reservations nobody can see, 计入下周期 income, and the home pace / 成数 budgets.
final class FixedFlowPaydayIntegrityTests: XCTestCase {
    private func d(_ text: String) -> Date { Dates.parse(text)! }

    // MARK: 1. Automatic linking

    private func billLedger() -> (Ledger, Account) {
        var ledger = FutureLedgerFixture.ledger()
        let other = Account(name: "另一张卡", balance: 0, at: d("2026-08-01"))
        ledger.accounts.append(other)
        var bill = Plan(title: "电费", amount: 18_000, dueDate: d("2026-11-20"), frequency: .monthly)
        bill.accountID = ledger.accounts[0].id; ledger.plans = [bill]
        return (ledger, other)
    }

    func testSameAmountOnAnotherCardOrWithoutTheNameIsNotLinkedAutomatically() throws {
        let now = d("2026-11-20 12:00")
        for (title, onOtherCard, linked) in [("午饭", false, false), ("电费", true, false), ("电费", false, true)] {
            var (ledger, other) = billLedger()
            var entry = FutureLedgerFixture.entry(ledger, date: "2026-11-19 10:00", amount: 18_000, title: title, category: "居住")
            if onOtherCard { entry.accountID = other.id }
            ledger.entries = [entry]
            let result = FixedFlows.autoLink(&ledger, addedEntryIDs: [entry.id], now: now)
            XCTAssertEqual(!result.isEmpty, linked, title)
            XCTAssertEqual(ledger.entries[0].planID != nil, linked, title)
        }
        // Linking by hand still offers the same-amount bill.
        var (ledger, _) = billLedger()
        let lunch = FutureLedgerFixture.entry(ledger, date: "2026-11-19 10:00", amount: 18_000)
        ledger.entries = [lunch]
        XCTAssertEqual(FixedFlows.matchingEntries(planID: ledger.plans[0].id, occurrence: d("2026-11-20"), in: ledger, now: now).map(\.id), [lunch.id])
    }

    // MARK: 2. Payday

    private func paydayLedger() -> Ledger {
        var value = Ledger()
        value.accounts = [Account(name: "Bank", balance: 1_000_000, at: d("2026-10-01"))]
        value.fixedSavings = 200_000; value.savingRule = .fixed(100_000)
        value.cycleAnchor = .payday; value.paydayConfirmSince = d("2026-11-15")
        var salary = Plan(title: "工资", amount: 800_000, dueDate: d("2026-10-15"), frequency: .monthly,
                          inflow: true, category: "工资奖金", nature: .income)
        salary.accountID = value.accounts[0].id
        value.plans = [salary]
        var october = Entry(date: d("2026-10-15 09:00"), amount: 800_000, nature: .income, accountID: value.accounts[0].id,
                            title: "工资", category: "工资奖金")
        october.subcategory = "工资"; october.planID = salary.id; october.occurrence = d("2026-10-15")
        value.entries = [october]
        value.plans[0].settledOccurrences = [d("2026-10-15")]
        return value
    }

    func testAllowancesAndSmallAmountsNeverStartAPeriod() throws {
        var value = paydayLedger()
        let account = value.accounts[0].id
        func income(_ title: String, _ amount: Int64, sub: String?) -> Entry {
            var entry = Entry(date: d("2026-11-07 09:00"), amount: amount, nature: .income, accountID: account, title: title, category: "工资奖金")
            entry.subcategory = sub; return entry
        }
        XCTAssertFalse(Payday.isSalary(income("餐补", 30_000, sub: "补贴")))
        XCTAssertFalse(Payday.isSalary(income("提公积金", 300_000, sub: "公积金")))
        XCTAssertFalse(Payday.isSalary(income("年终奖", 300_000, sub: "奖金")))
        XCTAssertTrue(Payday.isSalary(income("十一月", 800_000, sub: "工资")))
        // Titled 工资 but a few hundred yuan: not the pay this plan expects.
        let small = income("工资补差", 30_000, sub: nil)
        XCTAssertTrue(Payday.isSalary(small))
        XCTAssertFalse(Payday.isPlausibleReceipt(small, plan: value.plans[0], in: value))
        value.entries.append(small)
        XCTAssertTrue(FixedFlows.autoLink(&value, addedEntryIDs: [small.id], now: d("2026-11-07 12:00")).isEmpty)
        XCTAssertEqual(Finance.cycleInfo(in: value, now: d("2026-11-08 12:00")).start, d("2026-10-15"))
        // A manual record of it stays plain income too.
        var draft = EntryDraft(date: d("2026-11-08 09:00"), amount: 30_000, amountConfirmed: true, nature: .income,
                               accountID: account, title: "工资补差", category: "工资奖金")
        draft.subcategory = nil
        var change = ChangeSet(source: "手动", reason: "记一笔", items: [.addEntry(draft)]); change.createdAt = d("2026-11-08 09:00")
        try change.apply(to: &value)
        XCTAssertNil(value.entries.last?.planID)
        XCTAssertTrue(value.savingHistory.isEmpty)
    }

    private func confirmEarly(_ value: inout Ledger) throws -> UUID {
        let due = Payday.Due(planID: value.plans[0].id, occurrence: d("2026-11-15"), title: "工资", usual: 800_000, lateDays: 0)
        let at = d("2026-11-08 09:00")
        try Payday.confirm(due, amount: 800_000, extraToSavings: false, accountID: nil, in: &value, now: at)
        Savings.closeCycles(&value, now: at)
        XCTAssertEqual(value.savingHistory.count, 1)
        XCTAssertEqual(Finance.cycleInfo(in: value, now: at).start, d("2026-11-08"))
        return try XCTUnwrap(value.entries.last?.id)
    }

    func testDeletingAMistakenPaydayReopensItsClose() throws {
        var value = paydayLedger()
        let reserve = value.fixedSavings
        let id = try confirmEarly(&value)
        XCTAssertNotEqual(value.fixedSavings, reserve)
        let at = d("2026-11-08 10:00")
        try EntryRecovery.delete(id, from: &value, now: at)
        Savings.reopenUnendedCycle(&value, now: at)
        XCTAssertTrue(value.savingHistory.isEmpty)
        XCTAssertEqual(value.fixedSavings, reserve)
        XCTAssertEqual(Finance.cycleInfo(in: value, now: at).start, d("2026-10-15"))
        // Closing again does not close the reopened period before it really ends.
        Savings.closeCycles(&value, now: at)
        XCTAssertFalse(value.savingHistory.contains { $0.cycleStart == d("2026-10-15") })
    }

    func testAnAnsweredCloseStaysAndItsSavingIsNotAskedAgain() throws {
        var value = paydayLedger()
        let id = try confirmEarly(&value)
        // Somebody already answered this close's shortfall question.
        value.savingsTopupDecisions.append(SavingsTopupDecision(id: UUID(), withdrawals: [.cycleShortfall(value.savingHistory[0].cycleStart)],
                                                                date: d("2026-11-08 09:30"), amount: 0, transferID: nil))
        let at = d("2026-11-08 10:00")
        try EntryRecovery.delete(id, from: &value, now: at)
        Savings.reopenUnendedCycle(&value, now: at)
        XCTAssertEqual(value.savingHistory.count, 1)
        let period = Finance.spendableBreakdown(value, now: at)
        XCTAssertEqual(period.cycleStart, d("2026-10-15"))
        XCTAssertEqual(period.plannedSaving, 0)
    }

    func testLatePaydayConfirmedFromPendingStartsTheNewPeriodAndClosesTheOldOne() throws {
        var value = paydayLedger()
        let at = d("2026-11-17 09:00")
        let pending = SettingsSummary.pendingFixedOccurrences(in: value, now: at)
        XCTAssertEqual(pending.map(\.date), [d("2026-11-15")])
        try FixedFlows.settlePending(planID: value.plans[0].id, occurrence: d("2026-11-15"), in: &value, now: at)
        XCTAssertEqual(Finance.cycleInfo(in: value, now: at).start, d("2026-11-17"))
        XCTAssertEqual(value.savingHistory.last?.cycleStart, d("2026-10-15"))
        XCTAssertEqual(value.savingHistory.last?.cycleEnd, d("2026-11-16"))
        XCTAssertNil(Payday.due(in: value, now: at))
        XCTAssertTrue(SettingsSummary.pendingFixedOccurrences(in: value, now: at).isEmpty)
    }

    // MARK: 3. 自动扣款

    private func autoPayLedger() -> Ledger {
        var ledger = FutureLedgerFixture.ledger()
        var plan = Plan(title: "会员", amount: 2_500, dueDate: d("2026-11-18"), frequency: .monthly)
        plan.accountID = ledger.accounts[0].id; plan.autoPay = true
        ledger.plans = [plan]
        return ledger
    }

    func testDeletedAutoPayIsNotWrittenAgainAndPurgeSkipsItsPeriod() throws {
        var ledger = autoPayLedger()
        let now = d("2026-11-20 12:00")
        try XCTUnwrap(FixedFlows.autoSettle(in: ledger, now: now)).apply(to: &ledger)
        let id = try XCTUnwrap(ledger.entries.first?.id)
        try EntryRecovery.delete(id, from: &ledger, now: now)
        XCTAssertNil(FixedFlows.autoSettle(in: ledger, now: now))
        XCTAssertNil(FixedFlows.autoSettle(in: ledger, now: d("2026-11-25 12:00")))
        // Still owed and visible: it waits in 待确认.
        XCTAssertEqual(SettingsSummary.pendingFixedOccurrences(in: ledger, now: now).map(\.date), [d("2026-11-18")])
        // 30 days later 最近删除 forgets it; the period is skipped instead of charged again.
        let later = d("2026-12-21 12:00")
        RecentlyDeleted.purge(in: &ledger, now: later)
        XCTAssertTrue(ledger.entries.isEmpty)
        XCTAssertTrue(ledger.plans[0].isSkipped(on: d("2026-11-18")))
        let change = try XCTUnwrap(FixedFlows.autoSettle(in: ledger, now: later))
        try change.apply(to: &ledger)
        XCTAssertEqual(ledger.entries.compactMap(\.occurrence), [d("2026-12-18")])
    }

    func testRestoringAnAutoPayPeriodThatWasPaidAgainIsRefused() throws {
        var ledger = autoPayLedger()
        let now = d("2026-11-20 12:00")
        try XCTUnwrap(FixedFlows.autoSettle(in: ledger, now: now)).apply(to: &ledger)
        let id = try XCTUnwrap(ledger.entries.first?.id)
        let deleted = try EntryRecovery.delete(id, from: &ledger, now: now)
        var restored = ledger
        XCTAssertNoThrow(try RecentlyDeleted.restore(id, in: &restored, now: now))
        try FixedFlows.settle(planID: ledger.plans[0].id, occurrence: d("2026-11-18"), in: ledger, now: now).apply(to: &ledger)
        XCTAssertThrowsError(try RecentlyDeleted.restore(id, in: &ledger, now: now))
        XCTAssertThrowsError(try EntryRecovery.undoDelete(deleted, deletedAt: now, in: &ledger))
        XCTAssertEqual(ledger.activeEntries.filter { $0.planID == ledger.plans[0].id }.count, 1)
    }

    // MARK: 4. Reservations nobody could see

    func testOverdueBillsFromEarlierMonthsStayInPending() {
        var ledger = FutureLedgerFixture.ledger()
        var plan = Plan(title: "房贷", amount: 300_000, dueDate: d("2026-09-05"), frequency: .monthly)
        plan.accountID = ledger.accounts[0].id
        ledger.plans = [plan]
        let now = FutureLedgerFixture.now
        let pending = SettingsSummary.pendingFixedOccurrences(in: ledger, now: now)
        XCTAssertEqual(pending.map(\.date), [d("2026-09-05"), d("2026-10-05"), d("2026-11-05")])
        let reserved = Finance.funds(ledger, now: now).spendable.rows.first { $0.kind == .bills }?.occurrences ?? []
        XCTAssertEqual(Set(pending.map(\.id)), Set(reserved.map(\.id)))
    }

    func testOneOffPlanStaysListedUntilItsDayThenWaitsInPending() {
        var ledger = FutureLedgerFixture.ledger()
        var once = Plan(title: "年检", amount: 50_000, dueDate: d("2026-11-28"))
        once.accountID = ledger.accounts[0].id
        ledger.plans = [once]
        XCTAssertEqual(SettingsSummary.fixedPlans(in: ledger, now: FutureLedgerFixture.now).map(\.plan.title), ["年检"])
        XCTAssertTrue(SettingsSummary.subscriptions(in: ledger, now: FutureLedgerFixture.now).isEmpty)
        let after = d("2026-11-29 12:00")
        XCTAssertTrue(SettingsSummary.fixedPlans(in: ledger, now: after).isEmpty)
        XCTAssertEqual(SettingsSummary.pendingFixedOccurrences(in: ledger, now: after).map(\.title), ["年检"])
    }

    func testPlanMadeFromBillsOfDifferentAmountsOwesNothingForThem() throws {
        var ledger = FutureLedgerFixture.ledger()
        let account = ledger.accounts[0].id
        ledger.entries = [("2026-08-12", 1_000), ("2026-09-12", 1_200), ("2026-10-12", 1_500)].map { day, amount in
            Entry(date: d(day + " 09:00"), amount: amount, nature: .expense, accountID: account, title: "云盘", category: "数码")
        }
        let now = d("2026-11-10 12:00")
        let candidate = try XCTUnwrap(SubscriptionCheck.candidates(ledger: ledger, now: now).first { $0.planID == nil })
        try SubscriptionCheck.answer(candidate, choice: .stop, in: &ledger, now: now)
        let plan = try XCTUnwrap(ledger.plans.first)
        XCTAssertTrue(plan.estimated)
        XCTAssertEqual(plan.settledOccurrences, [d("2026-08-12"), d("2026-09-12"), d("2026-10-12")])
        XCTAssertTrue(Finance.occurrences(in: ledger, now: now, days: 1).filter { $0.planID == plan.id }.isEmpty)
    }

    // MARK: 5. 计入下周期

    func testIncomeForTheNextPeriodIsNotThisPeriodsLeftover() throws {
        func closed(deferred: Bool) throws -> CycleSaving {
            var ledger = FutureLedgerFixture.ledger()
            if deferred {
                var income = FutureLedgerFixture.entry(ledger, date: "2026-11-28 09:00", amount: 500_000, title: "工资", category: "工资奖金", nature: .income)
                income.countsFromCycleStart = d("2026-12-01")
                ledger.entries = [income]
                XCTAssertEqual(Finance.spendableBreakdown(ledger, now: d("2026-11-29 12:00")).rows.first { $0.kind == .nextCycle }?.amount, -500_000)
            }
            Savings.closeCycles(&ledger, now: d("2026-12-02 12:00"))
            return try XCTUnwrap(ledger.savingHistory.last)
        }
        XCTAssertEqual(try closed(deferred: true).unspent, try closed(deferred: false).unspent)
    }

    // MARK: 6. Pace and 成数 parts

    func testPaidFixedBillsDoNotMakeThePaceFast() {
        var ledger = FutureLedgerFixture.ledger()
        ledger.fixedSavings = 0; ledger.savingRule = nil
        var rent = Plan(title: "房租", amount: 400_000, dueDate: d("2026-11-02"), frequency: .monthly)
        rent.accountID = ledger.accounts[0].id
        ledger.plans = [rent]
        var paid = FutureLedgerFixture.entry(ledger, date: "2026-11-02 09:00", amount: 400_000, title: "房租", category: "居住")
        paid.planID = rent.id; paid.occurrence = d("2026-11-02")
        ledger.entries = [paid, FutureLedgerFixture.entry(ledger, date: "2026-11-03 12:00", amount: 10_000)]
        let period = Finance.spendableBreakdown(ledger, now: d("2026-11-04 12:00"))
        XCTAssertEqual(period.spent, 410_000)
        XCTAssertEqual(period.paceSpent, 10_000)
        XCTAssertEqual(period.waterBar?.fast, false)
    }

    func testFirstDaysToleratesOneLargerPurchase() {
        var ledger = FutureLedgerFixture.ledger()
        ledger.fixedSavings = 0; ledger.savingRule = nil
        // A 30-day period with ¥10,000: ¥2,500 on day one is a quarter, not yet an alarm; by day five it is.
        ledger.entries = [FutureLedgerFixture.entry(ledger, date: "2026-11-01 12:00", amount: 250_000)]
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: d("2026-11-01 18:00")).waterBar?.fast, false)
        ledger.entries.append(FutureLedgerFixture.entry(ledger, date: "2026-11-05 12:00", amount: 200_000))
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: d("2026-11-05 18:00")).waterBar?.fast, true)
    }

    func testMoneyAdvancedForOthersIsLeftOutOfThePace() {
        var ledger = FutureLedgerFixture.ledger()
        var dinner = FutureLedgerFixture.entry(ledger, date: "2026-11-10 20:00", amount: 40_000)
        dinner.pendingRecovery = .split; dinner.personalExpense = 10_000
        ledger.entries = [dinner]
        let period = Finance.spendableBreakdown(ledger, now: FutureLedgerFixture.now)
        XCTAssertEqual(period.spent, 40_000)
        XCTAssertEqual(period.paceSpent, 10_000)
    }

    func testOverspendingNeverGrowsShareParts() {
        var ledger = FutureLedgerFixture.ledger()
        ledger.fixedSavings = 0; ledger.savingRule = nil; ledger.partsMode = .share
        ledger.spendingParts = [SpendingPart(name: "吃饭", share: 5, categories: ["餐饮"])]
        ledger.entries = [FutureLedgerFixture.entry(ledger, date: "2026-11-05 12:00", amount: 1_200_000)]
        let over = SpendingParts.summary(ledger, now: FutureLedgerFixture.now)
        XCTAssertEqual(over.base, 1_000_000)
        ledger.entries.append(FutureLedgerFixture.entry(ledger, date: "2026-11-06 12:00", amount: 300_000))
        XCTAssertEqual(SpendingParts.summary(ledger, now: FutureLedgerFixture.now).base, 1_000_000)
    }

    func testRolloverIsCappedByTheLeftoverAndReleasedWhenSaved() throws {
        var ledger = FutureLedgerFixture.ledger()
        ledger.fixedSavings = 0; ledger.savingRule = nil; ledger.partLeftover = .rollOver
        let food = SpendingPart(name: "吃饭", amount: 600_000, categories: ["餐饮"])
        let fun = SpendingPart(name: "玩乐", amount: 600_000, categories: ["娱乐"])
        ledger.spendingParts = [food, fun]
        // ¥10,000 balance, ¥2,000 spent outside both parts: only ¥8,000 is really left.
        ledger.entries = [FutureLedgerFixture.entry(ledger, date: "2026-10-10 12:00", amount: 200_000, category: "交通")]
        Savings.closeCycles(&ledger, now: d("2026-11-01 12:00"))
        XCTAssertEqual(ledger.partCarry.values.reduce(0, +), 800_000)
        XCTAssertEqual(ledger.partCarry[food.id], 400_000)
        let record = try XCTUnwrap(Savings.pendingLeftover(in: ledger))
        try Savings.resolveLeftover(cycleStart: record.cycleStart, choice: .save, amount: 300_000, in: &ledger, now: d("2026-11-01 12:00"))
        XCTAssertEqual(ledger.partCarry.values.reduce(0, +), 500_000)
        XCTAssertEqual(SpendingParts.capped([food.id: 3, fun.id: 1], to: 2).values.reduce(0, +), 2)
    }
}
