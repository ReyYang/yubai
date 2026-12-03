import XCTest
@testable import YubaiCore

final class FixedFlowNewPlanTests: XCTestCase {
    private func day(_ text: String) -> Date { Dates.parse(text)! }
    private func dates(_ plan: Plan, count: Int) -> [String] {
        plan.schedule(through: day("2030-12-31")).prefix(count).map { Dates.text($0.date) }
    }
    private func monthly(_ chosen: Int, now: String) -> Plan {
        FixedFlows.newPlan(FixedFlowDraft(title: "房租", amount: 420_000, frequency: .monthly, monthlyDay: chosen, firstDate: day(now)), now: day(now))
    }

    func testFirstMonthlyDateIsThisMonthUntilTheDayPasses() {
        XCTAssertEqual(Dates.text(FixedFlows.firstMonthlyDate(day: 15, now: day("2026-12-01 09:00:00"))), "2026-12-15")
        XCTAssertEqual(Dates.text(FixedFlows.firstMonthlyDate(day: 15, now: day("2026-12-15 22:00:00"))), "2026-12-15")
        XCTAssertEqual(Dates.text(FixedFlows.firstMonthlyDate(day: 15, now: day("2026-12-20 09:00:00"))), "2027-01-15")
    }

    func testFirstMonthlyDateClampsToShortMonth() {
        XCTAssertEqual(Dates.text(FixedFlows.firstMonthlyDate(day: 31, now: day("2027-02-10"))), "2027-02-28")
        XCTAssertEqual(Dates.text(FixedFlows.firstMonthlyDate(day: 30, now: day("2028-02-29"))), "2028-02-29")
        XCTAssertEqual(Dates.text(FixedFlows.firstMonthlyDate(day: 31, now: day("2027-04-30"))), "2027-04-30")
    }

    func testNewMonthlyPlanStoresTheChosenDay() {
        let plan = monthly(15, now: "2026-12-01")
        XCTAssertEqual(plan.monthlyDay, 15)
        XCTAssertEqual(dates(plan, count: 2), ["2026-12-15", "2027-01-15"])
        XCTAssertEqual(dates(monthly(15, now: "2026-12-20"), count: 2), ["2027-01-15", "2027-02-15"])
    }

    func testDay31KeepsItsDayAfterShortMonths() {
        XCTAssertEqual(dates(monthly(31, now: "2026-12-01"), count: 4), ["2026-12-31", "2027-01-31", "2027-02-28", "2027-03-31"])
        XCTAssertEqual(dates(monthly(31, now: "2027-12-01"), count: 4), ["2027-12-31", "2028-01-31", "2028-02-29", "2028-03-31"])
    }

    func testQuarterlyAndYearlyStepFromTheChosenDate() {
        let quarterly = FixedFlows.newPlan(FixedFlowDraft(title: "物业", amount: 90_000, frequency: .quarterly, monthlyDay: 9, firstDate: day("2027-03-15")),
                                           now: day("2026-12-01"))
        XCTAssertNil(quarterly.monthlyDay)
        XCTAssertEqual(dates(quarterly, count: 4), ["2027-03-15", "2027-06-15", "2027-09-15", "2027-12-15"])
        let yearly = FixedFlows.newPlan(FixedFlowDraft(title: "保险", amount: 300_000, frequency: .yearly, firstDate: day("2027-03-15")), now: day("2026-12-01"))
        XCTAssertEqual(dates(yearly, count: 2), ["2027-03-15", "2028-03-15"])
        XCTAssertEqual(yearly.yearlyReserveSince, day("2026-12-01"))
    }

    func testDraftDefaultsAndFields() {
        let draft = FixedFlowDraft(title: "工资", amount: 1_200_000, frequency: .monthly, monthlyDay: 10, firstDate: day("2026-12-01"),
                                   inflow: true, category: "工资", installments: 12, autoPay: true, estimated: true)
        let plan = FixedFlows.newPlan(draft, now: day("2026-12-01 08:00:00"))
        XCTAssertEqual(plan.nature, .income); XCTAssertTrue(plan.inflow)
        XCTAssertEqual(plan.installments, 12); XCTAssertTrue(plan.estimated)
        XCTAssertEqual(plan.autoPaySince, day("2026-12-01"))
        XCTAssertEqual(FixedFlowDraft(title: "x", amount: 1, frequency: .monthly, firstDate: day("2026-12-01")).category, "其他支出")
        XCTAssertEqual(monthly(0, now: "2026-12-01").monthlyDay, 1)
        XCTAssertEqual(monthly(40, now: "2026-12-01").monthlyDay, 31)
    }

    func testMonthlyWithoutChosenDayUsesTheDateDay() {
        let plan = FixedFlows.newPlan(FixedFlowDraft(title: "话费", amount: 5_000, frequency: .monthly, firstDate: day("2026-12-08")), now: day("2026-12-01"))
        XCTAssertEqual(plan.monthlyDay, 8)
        XCTAssertEqual(dates(plan, count: 1), ["2026-12-08"])
        let later = FixedFlows.newPlan(FixedFlowDraft(title: "话费", amount: 5_000, frequency: .monthly, firstDate: day("2027-01-31")), now: day("2026-12-01"))
        XCTAssertEqual(later.monthlyDay, 31)
        XCTAssertEqual(dates(later, count: 2), ["2027-01-31", "2027-02-28"])
    }

    func testNewPlanStoresAPickedIconAndAutoStoresNone() {
        let picked = FixedFlowDraft(title: "Netflix", amount: 6_800, frequency: .monthly, monthlyDay: 20, firstDate: day("2026-12-01"), iconSlug: "netflix")
        XCTAssertEqual(FixedFlows.newPlan(picked, now: day("2026-12-01")).iconSlug, "netflix")
        var auto = picked; auto.iconSlug = nil
        XCTAssertNil(FixedFlows.newPlan(auto, now: day("2026-12-01")).iconSlug)
        auto.iconSlug = ""
        XCTAssertNil(FixedFlows.newPlan(auto, now: day("2026-12-01")).iconSlug)
    }
}

final class FixedFlowPaydayCutoffTests: XCTestCase {
    private func d(_ value: String) -> Date { Dates.parse(value)! }

    func testMovingTheSalaryAnchorEarlierOnTheSameDayPullsTheConfirmCutoff() throws {
        var ledger = Ledger()
        ledger.accounts = [Account(name: "Bank", balance: 1_000_000, at: d("2026-11-01"))]
        ledger.cycleAnchor = .payday; ledger.paydayConfirmSince = d("2027-01-15")
        var salary = FixedFlows.newPlan(FixedFlowDraft(title: "工资", amount: 800_000, frequency: .monthly, firstDate: d("2027-01-15"),
                                                       inflow: true, category: "工资奖金"), now: d("2026-12-01"))
        salary.accountID = ledger.accounts[0].id
        ledger.plans = [salary]
        XCTAssertEqual(salary.monthlyDay, 15)
        var moved = salary; moved.dueDate = d("2026-12-15")
        var change = ChangeSet(source: "用户操作", reason: "改账单", items: [.updatePlan(moved)]); change.createdAt = d("2026-12-01 09:00")
        try change.apply(to: &ledger)
        XCTAssertEqual(ledger.paydayConfirmSince, d("2026-12-15"))
    }
}
