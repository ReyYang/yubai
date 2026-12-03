#if DEBUG
import XCTest
import YubaiCore
@testable import YubaiApp

/// 改固定收支's save: only what the user moved reaches `FixedFlows.update`, and the payday-anchor lock
/// is judged on the plan as it would be saved.
final class FixedFlowFormTests: XCTestCase {
    private func d(_ value: String) -> Date { Dates.parse(value)! }

    private func ledger(salaryDay: Int? = nil) -> Ledger {
        var value = Ledger()
        value.accounts = [Account(name: "Bank", balance: 1_000_000, at: d("2026-11-01"))]
        value.cycleAnchor = .payday; value.paydayConfirmSince = d("2026-11-15")
        var salary = Plan(title: "工资", amount: 800_000, dueDate: d("2026-10-15"), frequency: .monthly,
                          inflow: true, category: "工资奖金", nature: .income)
        salary.accountID = value.accounts[0].id
        salary.monthlyDay = salaryDay
        var side = Plan(title: "副业", amount: 100_000, dueDate: d("2026-10-20"), frequency: .monthly,
                        inflow: true, category: "其他收入", nature: .income)
        side.accountID = value.accounts[0].id
        // Due on the 31st with no stored day: a short month's occurrence is clamped, the plan's day is not.
        let rent = Plan(title: "房租", amount: 300_000, dueDate: d("2026-10-31"), frequency: .monthly)
        value.plans = [salary, side, rent]
        return value
    }

    private func renamed(_ index: Int, in value: Ledger, now: Date) throws -> Plan {
        let old = value.plans[index]
        let initial = FixedFlowForm.load(planID: old.id, in: value, now: now)
        var form = initial; form.title += "（新）"
        let saved = try XCTUnwrap(form.saving(planID: old.id, initial: initial, in: value, now: now))
        XCTAssertNotNil(saved.change)
        return saved.plan
    }

    func testRenamingOnlyKeepsEveryDateField() throws {
        for (day, now) in [(nil, "2027-02-10 09:00"), (15, "2026-11-20 09:00"), (nil, "2026-11-20 09:00")] {
            let value = ledger(salaryDay: day)
            for index in value.plans.indices {
                let old = value.plans[index]
                let plan = try renamed(index, in: value, now: d(now))
                XCTAssertEqual(plan.title, old.title + "（新）")
                XCTAssertEqual(plan.dueDate, old.dueDate, "\(old.title) \(now)")
                XCTAssertEqual(plan.monthlyDay, old.monthlyDay, "\(old.title) \(now)")
                XCTAssertEqual(plan.frequency, old.frequency)
                XCTAssertEqual(plan.endDate, old.endDate)
                XCTAssertEqual(plan.previousOccurrences, old.previousOccurrences)
                XCTAssertEqual(plan.skippedOccurrences, old.skippedOccurrences)
                XCTAssertEqual(plan.occurrenceDateOverrides, old.occurrenceDateOverrides)
            }
        }
    }

    func testLoadUsesThePlansOwnDayNotTheClampedOccurrence() {
        let value = ledger()
        let form = FixedFlowForm.load(planID: value.plans[2].id, in: value, now: d("2027-02-10 09:00"))
        XCTAssertEqual(form.monthlyDay, 31)
    }

    func testPickingAnotherDayReschedules() throws {
        let value = ledger(), now = d("2026-11-20 09:00"), old = value.plans[2]
        let initial = FixedFlowForm.load(planID: old.id, in: value, now: now)
        var form = initial; form.monthlyDay = 5
        let saved = try XCTUnwrap(form.saving(planID: old.id, initial: initial, in: value, now: now))
        XCTAssertEqual(saved.plan.monthlyDay, 5)
        XCTAssertNotEqual(saved.plan.dueDate, old.dueDate)
    }

    func testAnchorLockFollowsTheEditedPlan() {
        let value = ledger(), now = d("2026-11-20 09:00")
        let salary = value.plans[0], side = value.plans[1]
        let salaryForm = FixedFlowForm.load(planID: salary.id, in: value, now: now)
        XCTAssertTrue(salaryForm.anchorLocked(planID: salary.id, initial: salaryForm, in: value, now: now))
        var yearly = salaryForm; yearly.frequency = .yearly
        XCTAssertFalse(yearly.anchorLocked(planID: salary.id, initial: salaryForm, in: value, now: now))

        let sideForm = FixedFlowForm.load(planID: side.id, in: value, now: now)
        XCTAssertFalse(sideForm.anchorLocked(planID: side.id, initial: sideForm, in: value, now: now))
        // Made a salary that pays before the 15th, it becomes the payday 还能花 counts from.
        var promoted = sideForm; promoted.category = "工资奖金"; promoted.monthlyDay = 1
        XCTAssertTrue(promoted.anchorLocked(planID: side.id, initial: sideForm, in: value, now: now))
    }

    func testSavingAPlanSyncRemovedThrowsAndKeepsNothing() throws {
        let value = ledger(), now = d("2026-11-20 09:00"), old = value.plans[2]
        let initial = FixedFlowForm.load(planID: old.id, in: value, now: now)
        var gone = value; gone.plans.removeAll { $0.id == old.id }
        var form = initial; form.title = "新名字"
        XCTAssertThrowsError(try form.saving(planID: old.id, initial: initial, in: gone, now: now)) {
            XCTAssertEqual($0 as? YubaiError, .invalid("找不到要修改的安排。"))
        }
    }

    /// Same rule as `FixedFlows.autoSettle`: on a calendar-month ledger a fortnightly sole income is the anchor.
    func testAnchorLockFollowsAutoSettleForAnyFrequency() {
        var value = ledger(); value.cycleAnchor = .calendarMonth
        value.plans = [value.plans[0]]
        let now = d("2026-11-20 09:00"), salary = value.plans[0]
        let initial = FixedFlowForm.load(planID: salary.id, in: value, now: now)
        var fortnightly = initial; fortnightly.frequency = .fortnightly
        XCTAssertTrue(fortnightly.anchorLocked(planID: salary.id, initial: initial, in: value, now: now))
    }

    /// The lock can only be judged with an amount that reads, so the amount turning valid (or not) is an input;
    /// its digits are not. Installments and the time are inputs too (the editor watches `timeRevision`).
    func testAnchorInputsFollowAmountValidityAndInstallments() {
        let value = ledger(), now = d("2026-11-20 09:00"), salary = value.plans[0]
        let initial = FixedFlowForm.load(planID: salary.id, in: value, now: now)
        var blank = initial; blank.amount = ""
        XCTAssertFalse(blank.anchorLocked(planID: salary.id, initial: initial, in: value, now: now), "nothing to judge without an amount")
        var typed = blank; typed.amount = "8000"
        XCTAssertNotEqual(blank.anchorInputs, typed.anchorInputs, "typing the amount in must re-judge the lock")
        XCTAssertEqual(typed.anchorLocked(planID: salary.id, initial: initial, in: value, now: now),
                       initial.anchorLocked(planID: salary.id, initial: initial, in: value, now: now))
        var more = typed; more.amount = "8001"
        XCTAssertEqual(typed.anchorInputs, more.anchorInputs, "digits alone never re-judge")
        var instalments = typed; instalments.installments = 3
        XCTAssertNotEqual(typed.anchorInputs, instalments.anchorInputs)
    }
    /// 图标: a pick alone makes the edit unsaved and is what 保存 writes; 自动 writes none; a new plan keeps its pick.
    func testIconPickIsAnEditOfItsOwn() throws {
        let value = ledger(), now = d("2026-11-20 09:00"), rent = value.plans[2]
        let initial = FixedFlowForm.load(planID: rent.id, in: value, now: now)
        XCTAssertNil(initial.iconSlug)
        var picked = initial; picked.iconSlug = "netflix"
        XCTAssertNotEqual(picked, initial, "an icon-only change is dirty")
        let saved = try XCTUnwrap(picked.saving(planID: rent.id, initial: initial, in: value, now: now))
        XCTAssertNotNil(saved.change); XCTAssertEqual(saved.plan.iconSlug, "netflix")
        XCTAssertEqual(saved.plan.title, rent.title); XCTAssertEqual(saved.plan.dueDate, rent.dueDate)

        var withIcon = value; withIcon.plans[2].iconSlug = "apple"
        let opened = FixedFlowForm.load(planID: rent.id, in: withIcon, now: now)
        XCTAssertEqual(opened.iconSlug, "apple", "editing preselects the stored icon")
        var auto = opened; auto.iconSlug = nil
        XCTAssertNil(try XCTUnwrap(auto.saving(planID: rent.id, initial: opened, in: withIcon, now: now)).plan.iconSlug)

        var fresh = FixedFlowForm.load(planID: nil, in: value, now: now)
        fresh.title = "Netflix"; fresh.amount = "68"; fresh.iconSlug = "spotify"
        XCTAssertEqual(try XCTUnwrap(fresh.saving(planID: nil, initial: fresh, in: value, now: now)).plan.iconSlug, "spotify")
    }
}
#endif
