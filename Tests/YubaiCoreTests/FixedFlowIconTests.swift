import XCTest
@testable import YubaiCore

/// YHU-17: every fixed-flow row knows the category its icon falls back to.
final class FixedFlowIconTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    func testAPlanFallsBackToItsOwnCategory() {
        var ledger = Ledger()
        let salary = Plan(title: "工资", amount: 1_000_000, dueDate: now, frequency: .monthly, inflow: true, category: "工资奖金", nature: .income)
        let gift = Plan(title: "捐款", amount: 10_000, dueDate: now, frequency: .monthly, category: "人情家庭")
        ledger.plans = [salary, gift]
        XCTAssertEqual(FixedFlows.iconCategory(planID: salary.id, inflow: true, in: ledger), "工资奖金")
        XCTAssertEqual(FixedFlows.iconCategory(planID: gift.id, inflow: false, in: ledger), "人情家庭")
    }

    func testARenamedOrRecategorisedPlanFollowsItsLatestCategory() {
        var ledger = Ledger()
        var plan = Plan(title: "李光洙 bubble", amount: 3_000, dueDate: now, frequency: .monthly, category: "娱乐")
        ledger.plans = [plan]
        plan.title = "bubble"; plan.category = "数码电器"
        ledger.plans = [plan]
        XCTAssertEqual(FixedFlows.iconCategory(planID: plan.id, inflow: false, in: ledger), "数码电器")
    }

    func testASharedRentWithoutAPlanFallsBackToHousingOrOtherIncome() {
        let ledger = Ledger()
        XCTAssertEqual(FixedFlows.iconCategory(planID: nil, inflow: false, in: ledger), "居住")
        XCTAssertEqual(FixedFlows.iconCategory(planID: nil, inflow: true, in: ledger), "其他收入")
        XCTAssertEqual(FixedFlows.iconCategory(planID: UUID(), inflow: false, in: ledger), "居住", "a deleted plan's leftover row")
    }

    func testEveryOccurrenceOfTheMonthCarriesAKnownCategory() {
        var ledger = Ledger()
        let plan = Plan(title: "工资", amount: 1_000_000, dueDate: now, frequency: .monthly, inflow: true, category: "工资奖金", nature: .income)
        ledger.plans = [plan]
        let names = Set(ledger.categories.map(\.name))
        for row in FixedFlows.occurrences(in: ledger, now: now) {
            XCTAssertTrue(names.contains(FixedFlows.iconCategory(planID: row.planID, inflow: row.inflow, in: ledger)))
        }
    }
}
