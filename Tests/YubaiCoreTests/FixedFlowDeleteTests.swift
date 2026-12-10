import XCTest
@testable import YubaiCore

/// 固定收支：停掉后删除（YHU-13，owner 选 A 软删除）。安排只是从列表里消失，记过的账单和各项读数都不变。
final class FixedFlowDeleteTests: XCTestCase {
    private let now = Dates.parse("2026-10-22 14:00:00")!
    private func date(_ text: String) -> Date { Dates.parse(text)! }
    private func fixture() -> Ledger {
        var ledger = Ledger(); ledger.accounts = [Account(name: "银行卡", balance: 2_000_000, at: date("2026-07-01"))]
        return ledger
    }
    private func payment(_ plan: Plan, on day: Date, in ledger: Ledger) -> Entry {
        var entry = Entry(date: day, amount: plan.amount, nature: plan.nature, accountID: ledger.accounts[0].id, title: plan.title, category: plan.category)
        entry.planID = plan.id; entry.occurrence = Dates.day(day); return entry
    }

    func testDeletingStoppedExpenseHidesPlanButKeepsEntriesLinkedAndReadingsUnchanged() throws {
        var ledger = fixture()
        var plan = Plan(title: "视频会员", amount: 2_500, dueDate: date("2026-08-05"), frequency: .monthly)
        plan.accountID = ledger.accounts[0].id
        ledger.plans = [plan]
        let august = payment(plan, on: date("2026-08-05"), in: ledger)
        let september = payment(plan, on: date("2026-09-05"), in: ledger)
        var trashed = payment(plan, on: date("2026-10-05"), in: ledger); trashed.deletedAt = date("2026-10-06")
        ledger.entries = [august, september, trashed]
        try FixedFlows.stop(planID: plan.id, resolution: .skip, in: ledger, now: now).apply(to: &ledger)
        XCTAssertEqual(SettingsSummary.stoppedFixedPlans(in: ledger, now: now).map(\.id), [plan.id])
        let entries = ledger.entries, subscriptions = ledger.stoppedSubscriptions
        XCTAssertFalse(subscriptions.isEmpty)
        let cash = Finance.funds(ledger, now: now).cash
        let paid = FixedFlowPayments(in: ledger, now: now).amount(for: ledger.plans[0])

        let change = try FixedFlows.delete(planID: plan.id, in: ledger, now: now)
        XCTAssertEqual(change.reason, "删除「视频会员」")
        XCTAssertEqual(change.preview(in: ledger), ["删除「视频会员」，已记的账单保留"])
        let decoded = try JSONDecoder().decode(ChangeSet.self, from: JSONEncoder().encode(change))
        XCTAssertEqual(decoded, change)
        XCTAssertTrue(try change.apply(to: &ledger).isEmpty)

        XCTAssertEqual(ledger.plans.map(\.id), [plan.id])
        XCTAssertEqual(ledger.plans[0].deletedAt, now)
        XCTAssertEqual(ledger.entries, entries)
        XCTAssertEqual(ledger.stoppedSubscriptions, subscriptions)
        XCTAssertEqual(Finance.funds(ledger, now: now).cash, cash)
        XCTAssertEqual(FixedFlowPayments(in: ledger, now: now).amount(for: ledger.plans[0]), paid)
        XCTAssertTrue(SettingsSummary.stoppedFixedPlans(in: ledger, now: now).isEmpty)
        XCTAssertTrue(FixedFlowArrangement.stopped(in: ledger, now: now).isEmpty)
        XCTAssertNoThrow(try ledger.validate())

        // Restoring the trashed payment stays valid: the plan it points at is still there.
        ledger.entries[2].deletedAt = nil
        XCTAssertNoThrow(try ledger.validate())
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        XCTAssertEqual(ledger.plans[0].deletedAt, now)

        // Applying it again changes nothing; a deleted plan cannot be resumed or deleted again.
        var again = ledger
        XCTAssertEqual(try change.apply(to: &again).count, 1)
        XCTAssertThrowsError(try FixedFlows.resume(id: plan.id, in: ledger, now: now))
        var resumed = ledger
        XCTAssertEqual(try ChangeSet(source: "用户操作", reason: "恢复", items: [.resumePlan(plan.id)]).apply(to: &resumed).count, 1)
        XCTAssertNotNil(resumed.plans[0].deletedAt)
    }

    func testDeletingStoppedPlanWithUnsettledPeriodStopsReminding() throws {
        var ledger = fixture()
        var plan = Plan(title: "房租", amount: 300_000, dueDate: date("2026-10-10"), frequency: .monthly)
        plan.accountID = ledger.accounts[0].id
        ledger.plans = [plan]
        // Stopped without settling: the 10/10 period is still waiting.
        try ChangeSet(source: "用户操作", reason: "停掉", items: [.endPlan(plan.id, now)]).apply(to: &ledger)
        XCTAssertEqual(FixedFlowArrangement.stopped(in: ledger, now: now).first?.pending.count, 1)
        XCTAssertTrue(Finance.occurrences(in: ledger, now: now, days: 1).contains { $0.planID == plan.id })

        try FixedFlows.delete(planID: plan.id, in: ledger, now: now).apply(to: &ledger)
        XCTAssertFalse(Finance.occurrences(in: ledger, now: now, days: 1).contains { $0.planID == plan.id })
        let month = FixedFlows.month(containing: now, in: ledger, asOf: now)
        XCTAssertTrue(month.occurrences.isEmpty)
        XCTAssertEqual(month.remainingOutflow, 0); XCTAssertEqual(month.overdueOutflow, 0)
    }

    func testNewBillDoesNotAutoLinkToDeletedPlansOpenPeriod() throws {
        var ledger = fixture()
        var plan = Plan(title: "房租", amount: 300_000, dueDate: date("2026-10-10"), frequency: .monthly)
        plan.accountID = ledger.accounts[0].id
        ledger.plans = [plan]
        try ChangeSet(source: "用户操作", reason: "停掉", items: [.endPlan(plan.id, now)]).apply(to: &ledger)
        let bill = Entry(date: date("2026-10-11 09:00:00"), amount: 300_000, nature: .expense, accountID: ledger.accounts[0].id, title: "房租", category: plan.category)
        ledger.entries = [bill]

        // Stopped only: the open 10/10 period still takes a matching bill.
        var stopped = ledger
        XCTAssertEqual(FixedFlows.autoLink(&stopped, addedEntryIDs: [bill.id], now: now).map(\.planID), [plan.id])

        // Deleted: 那期不再提醒, so the bill stays free.
        try FixedFlows.delete(planID: plan.id, in: ledger, now: now).apply(to: &ledger)
        XCTAssertTrue(FixedFlows.autoLink(&ledger, addedEntryIDs: [bill.id], now: now).isEmpty)
        XCTAssertNil(ledger.entries[0].planID)
        XCTAssertNoThrow(try ledger.validate())
    }

    func testDeletingStoppedSalaryKeepsIncomeEntriesLinked() throws {
        var ledger = fixture()
        let salary = Plan(title: "工资", amount: 800_000, dueDate: date("2026-09-10 18:00:00"), frequency: .monthly, inflow: true, category: "工资", nature: .income)
        ledger.plans = [salary]
        ledger.entries = [payment(salary, on: date("2026-09-10 18:00:00"), in: ledger), payment(salary, on: date("2026-10-10 18:00:00"), in: ledger)]
        try FixedFlows.stop(planID: salary.id, in: ledger, now: now).apply(to: &ledger)
        XCTAssertEqual(SettingsSummary.stoppedFixedPlans(in: ledger, now: now).map(\.id), [salary.id])
        XCTAssertTrue(SettingsSummary.fixedPlans(in: ledger, now: now).isEmpty)
        let cash = Finance.funds(ledger, now: now).cash, entries = ledger.entries

        try FixedFlows.delete(planID: salary.id, in: ledger, now: now).apply(to: &ledger)
        XCTAssertEqual(ledger.entries, entries)
        XCTAssertTrue(ledger.entries.allSatisfy { $0.planID == salary.id && $0.nature == .income })
        XCTAssertEqual(Finance.funds(ledger, now: now).cash, cash)
        XCTAssertTrue(SettingsSummary.stoppedFixedPlans(in: ledger, now: now).isEmpty)
        XCTAssertTrue(SettingsSummary.fixedPlans(in: ledger, now: now).isEmpty)
    }

    func testRunningPlanCannotBeDeletedAndNothingChanges() throws {
        var ledger = fixture()
        let plan = Plan(title: "健身房", amount: 19_900, dueDate: date("2026-10-30"), frequency: .monthly)
        ledger.plans = [plan]
        let before = ledger
        XCTAssertThrowsError(try FixedFlows.delete(planID: plan.id, in: ledger, now: now))
        XCTAssertThrowsError(try ChangeSet(source: "用户操作", reason: "删除", items: [.deletePlan(plan.id)]).apply(to: &ledger))
        XCTAssertEqual(ledger, before)
        XCTAssertTrue(SettingsSummary.stoppedFixedPlans(in: ledger, now: now).isEmpty)
    }

    func testStopWithDuePeriodOffersSettleOrSkipAndResumeBringsItBack() throws {
        var ledger = fixture()
        var plan = Plan(title: "房租", amount: 300_000, dueDate: date("2026-10-10"), frequency: .monthly)
        plan.accountID = ledger.accounts[0].id
        ledger.plans = [plan]
        XCTAssertEqual(FixedFlows.unsettled(planID: plan.id, in: ledger, now: now).count, 1)
        XCTAssertThrowsError(try FixedFlows.stop(planID: plan.id, in: ledger, now: now))

        var settled = ledger
        try FixedFlows.stop(planID: plan.id, resolution: .settle, in: settled, now: now).apply(to: &settled)
        XCTAssertEqual(settled.entries.count, 1); XCTAssertEqual(settled.entries[0].planID, plan.id)
        XCTAssertTrue(SettingsSummary.fixedPlans(in: settled, now: now).isEmpty)
        XCTAssertTrue(FixedFlows.unsettled(planID: plan.id, in: settled, now: now).isEmpty)

        var skipped = ledger
        try FixedFlows.stop(planID: plan.id, resolution: .skip, in: skipped, now: now).apply(to: &skipped)
        XCTAssertTrue(skipped.entries.isEmpty)
        XCTAssertEqual(SettingsSummary.stoppedFixedPlans(in: skipped, now: now).map(\.id), [plan.id])

        try FixedFlows.resume(id: plan.id, in: skipped, now: now).apply(to: &skipped)
        XCTAssertEqual(SettingsSummary.fixedPlans(in: skipped, now: now).map(\.plan.id), [plan.id])
        XCTAssertTrue(SettingsSummary.stoppedFixedPlans(in: skipped, now: now).isEmpty)
    }

    func testStoppedListLeavesOutOneOffPlansAndTransfers() throws {
        var ledger = fixture()
        let once = Plan(title: "年费", amount: 10_000, dueDate: date("2026-11-01"), frequency: .once)
        let monthly = Plan(title: "云盘", amount: 600, dueDate: date("2026-11-01"), frequency: .monthly)
        ledger.plans = [once, monthly]
        try ChangeSet(source: "用户操作", reason: "停掉", items: [.endPlan(once.id, now), .endPlan(monthly.id, now)]).apply(to: &ledger)
        XCTAssertEqual(SettingsSummary.stoppedFixedPlans(in: ledger, now: now).map(\.id), [monthly.id])
    }
}

/// Resuming after a long stop (YHU-13 review P1): the periods that fell due while stopped are skipped, not overdue.
final class FixedFlowResumeGapTests: XCTestCase {
    private func date(_ text: String) -> Date { Dates.parse(text)! }

    func testResumeAfterFourMonthsSkipsTheGapAndKeepsSpendable() throws {
        var ledger = Ledger(); ledger.accounts = [Account(name: "银行卡", balance: 2_000_000, at: date("2026-07-01"))]
        var plan = Plan(title: "视频会员", amount: 2_500, dueDate: date("2026-07-05"), frequency: .monthly)
        plan.accountID = ledger.accounts[0].id
        ledger.plans = [plan]
        let stopDay = date("2026-08-10 09:00:00"), resumeDay = date("2026-12-09 14:00:00")
        try FixedFlows.stop(planID: plan.id, resolution: .skip, in: ledger, now: stopDay).apply(to: &ledger)
        let before = Finance.funds(ledger, now: resumeDay)

        try FixedFlows.resume(id: plan.id, in: ledger, now: resumeDay).apply(to: &ledger)
        XCTAssertTrue(FixedFlows.unsettled(planID: plan.id, in: ledger, now: resumeDay).isEmpty)
        let after = Finance.funds(ledger, now: resumeDay)
        XCTAssertEqual(after.committed, before.committed)
        XCTAssertEqual(after.available, before.available)
        // 7/5 was skipped when it stopped (still due then); 9/5–12/5 fell in the gap. 8/5 was before the stop too.
        XCTAssertEqual(Set(ledger.plans[0].skippedOccurrences.map { Dates.text($0) }),
                       ["2026-07-05", "2026-08-05", "2026-09-05", "2026-10-05", "2026-11-05", "2026-12-05"])
        // The next period comes due as usual.
        XCTAssertEqual(SettingsSummary.fixedPlans(in: ledger, now: resumeDay).first?.due, Dates.day(date("2027-01-05")))
    }
}
