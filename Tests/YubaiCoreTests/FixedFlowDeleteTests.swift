import XCTest
@testable import YubaiCore

/// 固定收支：停掉后删除（YHU-13）。删掉的只是安排本身，记过的账单全部保留、只解除关联。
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

    func testDeletingStoppedExpenseKeepsEntriesAndBalanceAndUnlinksTrashedOnes() throws {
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
        XCTAssertFalse(ledger.stoppedSubscriptions.isEmpty)
        let cash = Finance.funds(ledger, now: now).cash

        let change = try FixedFlows.delete(planID: plan.id, in: ledger, now: now)
        XCTAssertEqual(change.reason, "删除「视频会员」")
        XCTAssertEqual(change.preview(in: ledger), ["删除「视频会员」，已记的账单保留"])
        let decoded = try JSONDecoder().decode(ChangeSet.self, from: JSONEncoder().encode(change))
        XCTAssertEqual(decoded, change)
        XCTAssertTrue(try change.apply(to: &ledger).isEmpty)

        XCTAssertTrue(ledger.plans.isEmpty)
        XCTAssertTrue(ledger.stoppedSubscriptions.isEmpty)
        XCTAssertEqual(ledger.entries.map(\.id), [august.id, september.id, trashed.id])
        XCTAssertTrue(ledger.entries.allSatisfy { $0.planID == nil && $0.occurrence == nil })
        XCTAssertEqual(ledger.entries.map(\.amount), [2_500, 2_500, 2_500])
        XCTAssertEqual(ledger.entries.map(\.date), [august.date, september.date, trashed.date])
        XCTAssertEqual(Finance.funds(ledger, now: now).cash, cash)
        XCTAssertTrue(SettingsSummary.stoppedFixedPlans(in: ledger, now: now).isEmpty)
        XCTAssertNoThrow(try ledger.validate())

        // Restoring the trashed payment later stays valid: it no longer points at a missing plan.
        ledger.entries[2].deletedAt = nil
        XCTAssertNoThrow(try ledger.validate())
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        XCTAssertEqual(ledger.entries.count, 3)

        // Applying it again finds nothing to delete.
        var again = ledger
        XCTAssertEqual(try change.apply(to: &again).count, 1)
        XCTAssertThrowsError(try FixedFlows.delete(planID: plan.id, in: ledger, now: now))
    }

    func testDeletingStoppedSalaryKeepsIncomeEntries() throws {
        var ledger = fixture()
        let salary = Plan(title: "工资", amount: 800_000, dueDate: date("2026-09-10 18:00:00"), frequency: .monthly, inflow: true, category: "工资", nature: .income)
        ledger.plans = [salary]
        ledger.entries = [payment(salary, on: date("2026-09-10 18:00:00"), in: ledger), payment(salary, on: date("2026-10-10 18:00:00"), in: ledger)]
        try FixedFlows.stop(planID: salary.id, in: ledger, now: now).apply(to: &ledger)
        XCTAssertEqual(SettingsSummary.stoppedFixedPlans(in: ledger, now: now).map(\.id), [salary.id])
        XCTAssertTrue(SettingsSummary.fixedPlans(in: ledger, now: now).isEmpty)
        let cash = Finance.funds(ledger, now: now).cash

        try FixedFlows.delete(planID: salary.id, in: ledger, now: now).apply(to: &ledger)
        XCTAssertTrue(ledger.plans.isEmpty)
        XCTAssertEqual(ledger.entries.count, 2)
        XCTAssertTrue(ledger.entries.allSatisfy { $0.planID == nil && $0.nature == .income })
        XCTAssertEqual(Finance.funds(ledger, now: now).cash, cash)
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
