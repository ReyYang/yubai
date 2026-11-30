import XCTest
@testable import YubaiCore

final class SpendableFromBalanceTests: XCTestCase {
    private let now = Dates.parse("2026-11-20 12:00")!
    private let opening = Dates.parse("2026-11-01")!
    private let nextMonth = Dates.parse("2026-12-01 12:00")!

    private func ledger(cash: Int64 = 6_560_000, saved: Int64 = 6_000_000) -> Ledger {
        var ledger = Ledger()
        ledger.accounts = [Account(name: "银行卡", balance: cash, at: opening)]
        ledger.cycleAnchor = .calendarMonth
        ledger.fixedSavings = saved
        return ledger
    }

    private func spendable(_ ledger: Ledger) -> SpendableBreakdown {
        Finance.spendableBreakdown(ledger, now: now)
    }

    func testOwnerBalanceAndOrderedFormula() {
        var ledger = ledger()
        ledger.savingRule = .fixed(500_000)
        let bill = Plan(title: "网费", amount: 6_622, dueDate: Dates.parse("2026-11-25")!)
        ledger.plans = [bill]
        let value = spendable(ledger)
        XCTAssertEqual(value.rawR, 53_378)
        XCTAssertEqual(value.state, .normal)
        XCTAssertEqual(value.rows.map(\.kind), [.balance, .savings, .saving, .bills])
        XCTAssertEqual(value.rows.map(\.amount), [6_560_000, -6_000_000, -500_000, -6_622])
        XCTAssertEqual(value.rows.map(\.title), ["现金余额", "存着", "这个月要攒", "还要付"])
        XCTAssertEqual(value.rows[0].accountIDs, ledger.accounts.map(\.id))
        XCTAssertEqual(value.rows[2].setting, ledger.savingRule)
        XCTAssertEqual(value.rows[3].occurrences.map(\.planID), [bill.id])
    }

    func testWindfallAndUnclassifiedInflowsCountWhenPosted() {
        var ledger = ledger()
        ledger.savingRule = .fixed(500_000)
        let before = spendable(ledger).rawR
        let bank = ledger.accounts[0].id
        ledger.entries.append(Entry(date: now, amount: 300_000, nature: .income, accountID: bank, title: "奖金"))
        XCTAssertEqual(spendable(ledger).rawR, before + 300_000)
        ledger.entries.append(Entry(date: now, amount: 12_345, nature: .unknownIn, accountID: bank, title: "转入"))
        XCTAssertEqual(spendable(ledger).rawR, before + 312_345)
        XCTAssertEqual(spendable(ledger).income, 300_000)
    }

    func testOverspentPreviousPeriodStillShowsShortfallAfterClose() {
        var ledger = ledger(cash: 6_280_000)
        ledger.savingRule = .fixed(280_000)
        ledger.entries.append(Entry(date: now, amount: 280_000, accountID: ledger.accounts[0].id, title: "超支"))
        XCTAssertEqual(spendable(ledger).rawR, -280_000)

        Savings.closeCycles(&ledger, now: nextMonth)

        let after = Finance.spendableBreakdown(ledger, now: nextMonth)
        XCTAssertEqual(ledger.savingHistory.last?.saved, 0)
        XCTAssertEqual(after.rawR, -280_000)
        XCTAssertEqual(after.state, .deficit(amount: 280_000, bill: nil))
        XCTAssertEqual(after.spent, 0)
        XCTAssertTrue(after.showsSpendableDeficit)
    }

    func testTakingFromSavingsIncreasesSpendableWithoutMovingCash() throws {
        var ledger = ledger()
        let before = Finance.funds(ledger, now: now)
        try Reserve.transfer(.take, amount: 50_000, in: &ledger, now: now)
        let after = Finance.funds(ledger, now: now)
        XCTAssertEqual(after.cash, before.cash)
        XCTAssertEqual(after.fixedSavingsTotal, before.fixedSavingsTotal - 50_000)
        XCTAssertEqual(after.spendable.rawR, before.spendable.rawR + 50_000)
    }

    func testCreditExpenseAndRepaymentAreDeductedOnce() throws {
        var ledger = ledger()
        let bank = ledger.accounts[0], credit = Account(name: "信用卡", kind: .credit, at: opening)
        ledger.accounts.append(credit)
        let before = spendable(ledger).rawR
        ledger.entries.append(Entry(date: now, amount: 120_000, accountID: credit.id, title: "消费"))
        let charged = spendable(ledger)
        XCTAssertEqual(charged.rawR, before - 120_000)
        XCTAssertEqual(charged.rows.map(\.kind), [.balance, .debt, .savings])
        XCTAssertEqual(charged.rows[1].amount, -120_000)
        let change = try EntrySaveMapper.makeChange(EntrySaveInput(type: .transfer, amountCents: 120_000,
            accountID: bank.id, destinationAccountID: credit.id, date: now), in: ledger, now: now)
        try change.apply(to: &ledger)
        XCTAssertEqual(spendable(ledger).rawR, charged.rawR)
        XCTAssertEqual(spendable(ledger).rows.map(\.kind), [.balance, .savings])
    }

    func testCloseMovesOnlyTheFundedTargetAndKeepsLeftoverSpendable() {
        var ledger = ledger(cash: 4_060_000)
        ledger.savingRule = .share(20)
        ledger.entries.append(Entry(date: now, amount: 2_500_000, nature: .income, accountID: ledger.accounts[0].id, title: "工资"))
        XCTAssertEqual(spendable(ledger).plannedSaving, 500_000)
        XCTAssertEqual(spendable(ledger).rawR, 60_000)

        Savings.closeCycles(&ledger, now: nextMonth)

        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 6_500_000)
        XCTAssertEqual(ledger.savingHistory.last?.saved, 500_000)
        XCTAssertEqual(ledger.savingHistory.last?.leftover, 0)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: nextMonth).rawR, 60_000)
        XCTAssertTrue(ledger.carryReleases.isEmpty)
        let once = ledger
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertEqual(ledger, once)
    }

    func testInvestmentTransfersReduceCashSavingsAndReturnDoesNotIncreaseIt() throws {
        for type in [EntryType.deposit, .transfer] {
            var ledger = ledger()
            let bank = ledger.accounts[0], invest = Account(name: "基金", kind: .investment, at: opening)
            ledger.accounts.append(invest)
            let before = spendable(ledger).rawR
            let change = try EntrySaveMapper.makeChange(EntrySaveInput(type: type, amountCents: 1_000_000,
                accountID: bank.id, destinationAccountID: invest.id, date: now), in: ledger, now: now)
            try change.apply(to: &ledger)

            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 5_000_000)
            XCTAssertEqual(spendable(ledger).rawR, before)
            let back = try EntrySaveMapper.makeChange(EntrySaveInput(type: .transfer, amountCents: 200_000,
                accountID: invest.id, destinationAccountID: bank.id, date: now), in: ledger, now: now)
            try back.apply(to: &ledger)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 5_000_000)
            XCTAssertEqual(spendable(ledger).rawR, before + 200_000)

            // Returning invested cash leaves the savings pot unchanged even with the old earmark.
            ledger.entries[ledger.entries.count - 1].intoFixedSavings = true
            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 5_000_000)
        }
    }

    func testInvestmentFloorDoesNotConsumeLaterSavings() throws {
        var ledger = ledger(cash: 150_000, saved: 50_000)
        let bank = ledger.accounts[0], invest = Account(name: "基金", kind: .investment, at: opening)
        ledger.accounts.append(invest)
        let change = try EntrySaveMapper.makeChange(EntrySaveInput(type: .deposit, amountCents: 100_000,
            accountID: bank.id, destinationAccountID: invest.id, date: now), in: ledger, now: now)
        try change.apply(to: &ledger)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 0)
        XCTAssertEqual(spendable(ledger).rawR, 50_000)
        ledger.setFixedSavingsTotal(0, now: now)
        XCTAssertEqual(ledger.fixedSavings, 50_000)
        ledger.savingRule = .fixed(20_000)
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 20_000)
        ledger.entries.append(Entry(date: nextMonth, amount: 10_000, nature: .income, accountID: bank.id,
                                    title: "存入", intoFixedSavings: true))
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 30_000)
        try Reconciliation.apply(&ledger, actual: [bank.id: 60_000], now: nextMonth)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 30_000)
    }

    func testReserveExpenseDecreasesCashAndSavingsEqually() throws {
        var ledger = ledger()
        let before = Finance.funds(ledger, now: now)
        let change = try EntrySaveMapper.makeChange(EntrySaveInput(type: .expense, amountCents: 50_000,
            accountID: ledger.accounts[0].id, date: now, exception: .reserve), in: ledger, now: now)
        try change.apply(to: &ledger)
        let after = Finance.funds(ledger, now: now)
        XCTAssertEqual(after.cash, before.cash - 50_000)
        XCTAssertEqual(after.fixedSavingsTotal, before.fixedSavingsTotal - 50_000)
        XCTAssertEqual(after.spendable.rawR, before.spendable.rawR)
    }

    func testCoverFromReserveRestoresSpendableWithoutMovingCash() throws {
        var ledger = ledger(cash: 5_950_000)
        let before = Finance.funds(ledger, now: now)
        try Overspend.cover(&ledger, source: .fromReserve, amount: 50_000, now: now)
        let after = Finance.funds(ledger, now: now)
        XCTAssertEqual(after.cash, before.cash)
        XCTAssertEqual(after.fixedSavingsTotal, before.fixedSavingsTotal - 50_000)
        XCTAssertEqual(after.spendable.rawR, 0)
    }

    func testEarmarkedIncomeIncreasesCashAndSavingsEqually() {
        var ledger = ledger()
        ledger.savingRule = .share(20)
        let before = Finance.funds(ledger, now: now)
        ledger.entries.append(Entry(date: now, amount: 300_000, nature: .income, accountID: ledger.accounts[0].id,
                                    title: "奖金", intoFixedSavings: true))
        let after = Finance.funds(ledger, now: now)
        XCTAssertEqual(after.cash, before.cash + 300_000)
        XCTAssertEqual(after.fixedSavingsTotal, before.fixedSavingsTotal + 300_000)
        XCTAssertEqual(after.spendable.rawR, before.spendable.rawR)
        XCTAssertEqual(after.spendable.plannedSaving, 0)
    }

    func testLegacyCarryReleaseStillReducesSavingsAndOldGapIsIgnored() throws {
        var ledger = ledger()
        let priorStart = Dates.parse("2026-10-01")!
        let priorEnd = Dates.parse("2026-10-31")!
        ledger.savingHistory = [CycleSaving(cycleStart: priorStart, cycleEnd: priorEnd, income: 500_000,
            target: 300_000, saved: 300_000, leftover: 50_000, autoSaved: true)]
        ledger.carryReleases = [CarryRelease(id: UUID(), sourceCycleStart: priorStart, cycleStart: opening,
                                            date: now, amount: 50_000)]
        let oldGap = PeriodReconciliation(cycleStart: opening, date: now, floor: 20_000, entryIDs: [])
        ledger.periodReconciliations = [oldGap]

        var restored = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        XCTAssertEqual(restored.carryReleases, ledger.carryReleases)
        XCTAssertEqual(restored.periodReconciliations, [oldGap])
        XCTAssertEqual(restored.fixedSavingsTotal(now: now), 5_950_000)
        XCTAssertEqual(spendable(restored).rawR, 610_000)

        try Reconciliation.apply(&restored, actual: [restored.accounts[0].id: 6_550_000], now: now)
        XCTAssertEqual(restored.periodReconciliations, [oldGap])
        XCTAssertEqual(spendable(restored).rawR, 600_000)
    }

    func testMissingOpeningBalanceFallsBackUntilReconciled() throws {
        var ledger = ledger(cash: 0, saved: 0)
        ledger.accounts[0].anchorDate = Date(timeIntervalSince1970: -2_208_988_800)
        ledger.entries.append(Entry(date: now, amount: 20_000, accountID: ledger.accounts[0].id, title: "支出"))
        XCTAssertEqual(spendable(ledger).state, .spentFallback)
        XCTAssertEqual(spendable(ledger).headlineAmount, 20_000)
        XCTAssertFalse(spendable(ledger).offersFormula)

        try Reconciliation.apply(&ledger, actual: [ledger.accounts[0].id: 0], now: now)
        XCTAssertEqual(spendable(ledger).state, .normal)
        XCTAssertEqual(spendable(ledger).rows.map(\.amount), [0])
    }
}
