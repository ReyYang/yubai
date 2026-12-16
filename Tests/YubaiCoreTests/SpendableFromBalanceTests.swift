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

    func testInvestmentTransfersUseExplicitSourceAndReturnDestination() throws {
        for type in [EntryType.deposit, .transfer] {
            var ledger = ledger()
            let bank = ledger.accounts[0], invest = Account(name: "基金", kind: .investment, at: opening)
            ledger.accounts.append(invest)
            let before = spendable(ledger).rawR
            // Default buy (from spendable): 存着 unchanged, 还能花 −1,000,000.
            let fromSpendable = try EntrySaveMapper.makeChange(EntrySaveInput(type: type, amountCents: 1_000_000,
                accountID: bank.id, destinationAccountID: invest.id, date: now), in: ledger, now: now)
            try fromSpendable.apply(to: &ledger)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 6_000_000)
            XCTAssertEqual(spendable(ledger).rawR, before - 1_000_000)

            // Explicit buy from 存着: 存着 −1,000,000, 还能花 unchanged.
            let fromReserve = try EntrySaveMapper.makeChange(EntrySaveInput(type: type, amountCents: 1_000_000,
                accountID: bank.id, destinationAccountID: invest.id, date: now, exception: .reserve), in: ledger, now: now)
            try fromReserve.apply(to: &ledger)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 5_000_000)
            XCTAssertEqual(spendable(ledger).rawR, before - 1_000_000)

            // Redemption into spendable: 存着 unchanged, 还能花 +200,000.
            let backSpendable = try EntrySaveMapper.makeChange(EntrySaveInput(type: .transfer, amountCents: 200_000,
                accountID: invest.id, destinationAccountID: bank.id, date: now), in: ledger, now: now)
            try backSpendable.apply(to: &ledger)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 5_000_000)
            XCTAssertEqual(spendable(ledger).rawR, before - 800_000)

            // Redemption back into 存着: 存着 +200,000, 还能花 unchanged.
            let backReserve = try EntrySaveMapper.makeChange(EntrySaveInput(type: .transfer, amountCents: 200_000,
                accountID: invest.id, destinationAccountID: bank.id, date: now, keepInFixedSavings: true), in: ledger, now: now)
            try backReserve.apply(to: &ledger)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 5_200_000)
            XCTAssertEqual(spendable(ledger).rawR, before - 800_000)
        }
    }

    func testReserveFundedInvestmentRejectsOverdrawAndDoesNotConsumeLaterSavings() throws {
        var ledger = ledger(cash: 150_000, saved: 50_000)
        let bank = ledger.accounts[0], invest = Account(name: "基金", kind: .investment, at: opening)
        ledger.accounts.append(invest)
        let overdraw = try EntrySaveMapper.makeChange(EntrySaveInput(type: .deposit, amountCents: 100_000,
            accountID: bank.id, destinationAccountID: invest.id, date: now, exception: .reserve), in: ledger, now: now)
        XCTAssertThrowsError(try overdraw.apply(to: &ledger)) { error in
            XCTAssertEqual(error as? YubaiError, .invalid("存着的钱不够。"))
        }
        let exact = try EntrySaveMapper.makeChange(EntrySaveInput(type: .deposit, amountCents: 50_000,
            accountID: bank.id, destinationAccountID: invest.id, date: now, exception: .reserve), in: ledger, now: now)
        try exact.apply(to: &ledger)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 0)
        XCTAssertEqual(spendable(ledger).rawR, 100_000)
        ledger.setFixedSavingsTotal(0, now: now)
        XCTAssertEqual(ledger.fixedSavings, 50_000)
        let afterClose = Dates.parse("2027-01-01 12:00")!
        Savings.closeCycles(&ledger, now: nextMonth)
        ledger.savingRule = .fixed(20_000)
        Savings.closeCycles(&ledger, now: afterClose)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: afterClose), 20_000)
        ledger.entries.append(Entry(date: afterClose, amount: 10_000, nature: .income, accountID: bank.id,
                                    title: "存入", intoFixedSavings: true))
        XCTAssertEqual(ledger.fixedSavingsTotal(now: afterClose), 30_000)
        try Reconciliation.apply(&ledger, actual: [bank.id: 60_000], now: afterClose)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: afterClose), 30_000)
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

    func testBackdatedReservePurchaseNeedsSavingsAtItsPosting() throws {
        var ledger = ledger(cash: 100_000, saved: 0)
        let bank = ledger.accounts[0].id
        ledger.entries.append(Entry(date: now, amount: 10_000, nature: .income, accountID: bank,
                                    title: "存入", intoFixedSavings: true))
        let date = Dates.parse("2026-11-10 12:00")!
        let purchase = try EntrySaveMapper.makeChange(EntrySaveInput(type: .expense, amountCents: 8_000,
            accountID: bank, date: date, exception: .reserve), in: ledger, now: now)
        let before = ledger

        XCTAssertThrowsError(try ManualBookkeeping.available(after: purchase, in: ledger, now: now))
        XCTAssertThrowsError(try purchase.apply(to: &ledger)) { error in
            XCTAssertEqual(error as? YubaiError, .invalid("存着的钱不够。"))
        }
        XCTAssertTrue(ledger == before)

        ledger = before
        ledger.entries.append(Entry(date: Dates.addDays(-1, to: date), amount: 8_000, nature: .income,
                                    accountID: bank, title: "存入", intoFixedSavings: true))
        XCTAssertEqual(try ManualBookkeeping.available(after: purchase, in: ledger, now: now), 100_000)
        try purchase.apply(to: &ledger)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 10_000)
        XCTAssertEqual(spendable(ledger).rawR, 100_000)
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
    func testCashDepositFulfillsThePlanAndIsNotMergedAgainOnClose() throws {
        var ledger = ledger(cash: 1_000_000, saved: 0)
        let savings = Account(name: "储蓄卡", at: opening)
        ledger.accounts.append(savings)
        ledger.savingRule = .fixed(200_000)
        try deposit(200_000, into: savings, in: &ledger)

        // YHU-8: 存着与本月先攒独立，手动/转账存入存着不再抵扣本月先攒。
        XCTAssertEqual(spendable(ledger).rawR, 600_000)
        XCTAssertEqual(spendable(ledger).remainingSaving, 200_000)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 200_000)
        Savings.closeCycles(&ledger, now: nextMonth)

        let reloaded = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        XCTAssertEqual(reloaded.savingHistory.last?.saved, 200_000)
        XCTAssertEqual(reloaded.fixedSavingsTotal(now: nextMonth), 400_000)
        XCTAssertEqual(Finance.closedFormula(reloaded, cycleStart: opening).remaining, 600_000)
        // 算法甲: no income or expense entries recorded → review saved is 0.
        XCTAssertEqual(OverviewAnalytics.review(in: reloaded, selection: .previous, now: nextMonth).saved, 0)
    }

    func testInvestmentBuysNeverOffsetRemainingSavingPlan() throws {
        for (amount, startingSavings, fromReserve, expectedSavings, expectedDeltaRawR) in [
            (200_000 as Int64, 0 as Int64, false, 0 as Int64, -200_000 as Int64),
            (300_000, 500_000, true, 200_000, 0)
        ] {
            var ledger = ledger(cash: 1_000_000, saved: startingSavings)
            let investment = Account(name: "余额宝", kind: .investment, at: opening)
            ledger.accounts.append(investment)
            ledger.savingRule = .fixed(200_000)
            let before = spendable(ledger).rawR
            try deposit(amount, into: investment, exception: fromReserve ? .reserve : nil, in: &ledger)

            XCTAssertEqual(spendable(ledger).rawR, before + expectedDeltaRawR)
            XCTAssertEqual(spendable(ledger).remainingSaving, 200_000)
            XCTAssertEqual(spendable(ledger).rows.first { $0.kind == .saving }?.amount, -200_000)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), expectedSavings)
            Savings.closeCycles(&ledger, now: nextMonth)

            XCTAssertEqual(ledger.savingHistory.last?.saved, 200_000)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), expectedSavings + 200_000)
            XCTAssertEqual(Finance.spendableBreakdown(ledger, now: nextMonth).rawR, before + expectedDeltaRawR - 200_000)
        }
    }

    func testPartialDepositLeavesOnlyCashCoveredRemainderForClose() throws {
        var ledger = ledger(cash: 700_000, saved: 500_000)
        ledger.savingRule = .fixed(300_000)
        // rawR is already -100,000 (available == 0), so manual putBack is rejected.
        XCTAssertThrowsError(try Reserve.transfer(.putBack, amount: 100_000, in: &ledger, now: now)) {
            XCTAssertEqual($0 as? YubaiError, .invalid("还能花的金额不够。"))
        }
        ledger.entries.append(Entry(date: now, amount: 250_000, accountID: ledger.accounts[0].id, title: "支出"))
        let heavyOver = spendable(ledger)
        XCTAssertEqual(heavyOver.rawR, -350_000)
        XCTAssertEqual(heavyOver.rows.first { $0.kind == .saving }?.amount, -300_000)
        XCTAssertEqual(heavyOver.savingCovered, 0)
        // With 50,000 expense instead, cash = 650,000, saved = 500,000, remainingSaving = 300,000 → savingCovered = 150,000.
        ledger.entries[0].amount = 50_000
        let coveredValue = spendable(ledger)
        XCTAssertEqual(coveredValue.rawR, -150_000)
        XCTAssertEqual(coveredValue.rows.first { $0.kind == .saving }?.amount, -300_000)
        XCTAssertEqual(coveredValue.savingCovered, 150_000)
        Savings.closeCycles(&ledger, now: nextMonth)

        XCTAssertEqual(ledger.savingHistory.last?.saved, 150_000)
        XCTAssertEqual(ledger.savingHistory.last?.shortfall, 150_000)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 650_000)
    }

    func testReconciliationPreservesDepositCreditAndClosesOnlyTheRemainder() throws {
        for usePutBack in [false, true] {
            var ledger = ledger(cash: 100_000, saved: 30_000)
            let destination = Account(name: "存入账户", kind: .bank, at: opening)
            ledger.accounts.append(destination)
            ledger.savingRule = .fixed(20_000)
            if usePutBack {
                try Reserve.transfer(.putBack, amount: 10_000, in: &ledger, now: now)
            } else {
                try deposit(10_000, into: destination, in: &ledger)
            }
            let reconcileAt = Dates.addDays(1, to: now)
            let actual = Dictionary(uniqueKeysWithValues: Reconciliation.rows(in: ledger, now: reconcileAt).map { ($0.id, $0.book) })
            let before = Finance.funds(ledger, now: reconcileAt)

            // YHU-8: 存着 +10,000, 本月先攒保持 20,000, 还能花 = 100,000 - 40,000 - 20,000 = 40,000.
            XCTAssertEqual(before.spendable.remainingSaving, 20_000)
            XCTAssertEqual(before.spendable.rawR, 40_000)
            XCTAssertEqual(Reconciliation.preview(ledger, actual: actual, now: reconcileAt).spendableAfter, before.spendable)
            try Reconciliation.apply(&ledger, actual: actual, now: reconcileAt)
            let after = Finance.funds(ledger, now: reconcileAt)
            XCTAssertEqual(after.spendable, before.spendable)
            XCTAssertEqual(after.fixedSavingsTotal, before.fixedSavingsTotal)

            Savings.closeCycles(&ledger, now: nextMonth)
            let record = try XCTUnwrap(ledger.savingHistory.last)
            XCTAssertNil(record.depositsApplied)
            XCTAssertEqual(record.savedAtClose, 20_000)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), before.fixedSavingsTotal + 20_000)
        }
    }

    func testOverlappingCycleDoesNotReuseAClosedCyclesDeposit() throws {
        var ledger = ledger(cash: 100_000, saved: 30_000)
        ledger.savingRule = .fixed(10_000)
        try Reserve.transfer(.putBack, amount: 10_000, in: &ledger, now: Dates.parse("2026-11-25 12:00")!)
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertNil(ledger.savingHistory.last?.depositsApplied)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 50_000)

        try CycleStart.set(day: 20, weekendShift: false, in: &ledger, now: nextMonth)
        let afterSwitch = Finance.spendableBreakdown(ledger, now: nextMonth)
        XCTAssertEqual(afterSwitch.cycleStart, Dates.parse("2026-11-20"))
        XCTAssertEqual(afterSwitch.remainingSaving, 10_000)
        XCTAssertEqual(afterSwitch.rawR, 40_000)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 50_000)

        try Reserve.transfer(.putBack, amount: 12_000, in: &ledger, now: nextMonth)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: nextMonth).remainingSaving, 10_000)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 62_000)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: nextMonth).rawR, 28_000)
    }

    func testEarlierCashDepositUsesPlanWhileLaterInvestmentStaysIndependent() throws {
        var ledger = ledger(cash: 1_000_000, saved: 500_000)
        let savings = Account(name: "储蓄卡", at: opening)
        let investment = Account(name: "余额宝", kind: .investment, at: opening)
        ledger.accounts += [savings, investment]
        ledger.savingRule = .fixed(200_000)
        try deposit(150_000, into: savings, in: &ledger)
        ledger.entries.append(Entry(date: now, amount: 100_000, nature: .investBuy, accountID: savings.id, title: "申购", savingsSide: .spendable))
        // YHU-8: 存着 650,000, 本月先攒保持 200,000, 现金 900,000 → 还能花 50,000.
        XCTAssertEqual(spendable(ledger).remainingSaving, 200_000)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 650_000)
        XCTAssertEqual(spendable(ledger).rawR, 50_000)
    }

    func testLatePaydayDepositsShareTheSamePlanAcrossTheScheduledBoundary() throws {
        var ledger = LedgerFixture.ledger()
        ledger.paydayConfirmSince = Dates.parse("2026-12-10")!
        let late = Dates.parse("2026-12-12 12:00")!
        try Reserve.transfer(.putBack, amount: 150_000, in: &ledger, now: Dates.parse("2026-12-09 12:00")!)
        let remainingAvailable = Finance.funds(ledger, now: late).available
        let savedBeforeLate = ledger.fixedSavingsTotal(now: late)
        XCTAssertGreaterThan(remainingAvailable, 0)
        XCTAssertThrowsError(try Reserve.transfer(.putBack, amount: remainingAvailable + 1, in: &ledger, now: late)) {
            XCTAssertEqual($0 as? YubaiError, .invalid("还能花的金额不够。"))
        }
        try Reserve.transfer(.putBack, amount: remainingAvailable, in: &ledger, now: late)

        let value = Finance.spendableBreakdown(ledger, now: late)
        XCTAssertEqual(value.cycleStart, Dates.parse("2026-11-10")!)
        XCTAssertEqual(value.remainingSaving, 200_000)
        XCTAssertEqual(value.rawR, 0)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: late), savedBeforeLate + remainingAvailable)
    }

    func testFirstUseDoesNotCloseThePreviousMonth() {
        let firstUse = Dates.parse("2026-12-03 12:00")!
        var ledger = ledger(cash: 1_000_000, saved: 0)
        ledger.accounts[0].anchorDate = firstUse
        ledger.accounts[0].openingDate = firstUse
        ledger.savingRule = .fixed(200_000)

        Savings.closeCycles(&ledger, now: firstUse)

        XCTAssertTrue(ledger.savingHistory.isEmpty)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: firstUse), 0)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: firstUse).rawR, 800_000)
        ledger.entries.append(Entry(date: now, amount: 100, accountID: ledger.accounts[0].id, title: "旧账"))
        Savings.closeCycles(&ledger, now: firstUse)
        XCTAssertEqual(ledger.savingHistory.last?.saved, 200_000)
    }

    func testFirstUseReconcilingThePlaceholderCashAccountDoesNotCloseThePreviousMonth() throws {
        let firstUse = Dates.parse("2026-12-03 12:00")!
        var ledger = Ledger()
        ledger.cycleAnchor = .calendarMonth
        ledger.accounts = [Account(name: "现金", kind: .cash, balance: 0, at: Date(timeIntervalSince1970: -2_208_988_800))]
        ledger.savingRule = .fixed(200_000)
        _ = try Reconciliation.reconcileAccount(&ledger, accountID: ledger.accounts[0].id, actualBalance: 1_000_000, now: firstUse)

        Savings.closeCycles(&ledger, now: firstUse)

        XCTAssertTrue(ledger.savingHistory.isEmpty)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: firstUse), 0)
    }

    func testReconcilingCashOnPaydayMorningStillClosesTheEndedMonth() throws {
        let payday = Dates.parse("2026-12-01 08:00")!
        var ledger = ledger(cash: 1_000_000, saved: 0)
        ledger.savingRule = .fixed(200_000)
        _ = try Reconciliation.reconcileAccount(&ledger, accountID: ledger.accounts[0].id, actualBalance: 1_000_000, now: payday)
        XCTAssertGreaterThan(ledger.accounts[0].anchorDate, Dates.parse("2026-11-30")!)

        Savings.closeCycles(&ledger, now: payday)

        XCTAssertEqual(ledger.savingHistory.last?.cycleStart, Dates.parse("2026-11-01")!)
        XCTAssertEqual(ledger.savingHistory.last?.saved, 200_000)
    }

    func testFirstUseCloseRequiresACashPostingBeforeTheBoundary() {
        let firstUse = Dates.parse("2026-12-03 12:00")!
        var ledger = ledger(cash: 100_000, saved: 0)
        ledger.accounts[0].anchorDate = firstUse
        ledger.accounts[0].openingDate = firstUse
        ledger.savingRule = .fixed(20_000)
        let investment = Account(name: "基金", kind: .investment, at: opening)
        ledger.accounts.append(investment)
        ledger.entries.append(Entry(date: now, amount: 5_000, nature: .income, accountID: investment.id, title: "分红"))

        Savings.closeCycles(&ledger, now: firstUse)
        XCTAssertTrue(ledger.savingHistory.isEmpty)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: firstUse), 0)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: firstUse).rawR, 80_000)

        var transfer = Entry(date: now, amount: 5_000, nature: .transfer, accountID: investment.id, title: "转账")
        transfer.otherAccountID = ledger.accounts[0].id
        transfer.otherDate = firstUse
        ledger.entries.append(transfer)
        Savings.closeCycles(&ledger, now: firstUse)
        XCTAssertTrue(ledger.savingHistory.isEmpty)

        transfer.date = firstUse
        transfer.otherDate = now
        ledger.entries[1] = transfer
        Savings.closeCycles(&ledger, now: firstUse)
        XCTAssertEqual(ledger.savingHistory.last?.saved, 20_000)
    }

    func testReserveExpenseAfterInvestmentCannotOverdrawSavingsOrClaimAnUnfundedRefund() throws {
        var ledger = ledger(cash: 500_000, saved: 50_000)
        let investment = Account(name: "余额宝", kind: .investment, at: opening)
        ledger.accounts.append(investment)
        try deposit(50_000, into: investment, exception: .reserve, in: &ledger)
        let bank = ledger.accounts[0].id
        let expense = Entry(date: now, amount: 30_000, accountID: bank, title: "支出", fromReserve: true)
        ledger.entries.append(expense)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 0)
        XCTAssertEqual(spendable(ledger).rawR, 420_000)
        XCTAssertNil(spendable(ledger).rows.first { $0.kind == .savings })

        var refund = Entry(date: nextMonth, amount: 30_000, nature: .refund, accountID: bank, title: "退款")
        refund.relatedEntryID = expense.id
        ledger.entries += [refund, Entry(date: nextMonth, amount: 10_000, nature: .income, accountID: bank,
                                         title: "存入", intoFixedSavings: true)]
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 10_000)
    }

    func testInvestmentBeforeTheCashAnchorNeitherCreditsPlanNorReducesSavings() {
        var ledger = ledger(cash: 800_000, saved: 400_000)
        ledger.accounts[0].anchorDate = now; ledger.accounts[0].openingDate = now
        ledger.savingRule = .fixed(200_000)
        let investment = Account(name: "余额宝", kind: .investment, at: opening)
        ledger.accounts.append(investment)
        var entry = Entry(date: Dates.addDays(-1, to: now), amount: 300_000, nature: .transfer,
                          accountID: ledger.accounts[0].id, title: "申购", fromReserve: true)
        entry.otherAccountID = investment.id
        entry.recordedAt = now.addingTimeInterval(1)
        ledger.entries.append(entry)

        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 400_000)
        XCTAssertEqual(spendable(ledger).remainingSaving, 200_000)
        XCTAssertEqual(spendable(ledger).rawR, 200_000)

        let later = Dates.addDays(1, to: now)
        ledger.entries.append(Entry(date: later, amount: 50_000, nature: .investBuy,
                                    accountID: ledger.accounts[0].id, title: "申购", fromReserve: true))
        XCTAssertEqual(ledger.fixedSavingsTotal(now: later), 350_000)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: later).rawR, 200_000)
    }

    func testOneSidedInvestmentBuyStaysDecoupledInOpenCycleAndRespectsExplicitSavingsSide() throws {
        var ledger = ledger(cash: 1_000_000, saved: 500_000)
        ledger.savingRule = .fixed(200_000)
        ledger.entries.append(Entry(date: now, amount: 300_000, nature: .investBuy,
                                    accountID: ledger.accounts[0].id, title: "导入申购"))
        // Open-cycle imported/legacy one-sided investBuy (savingsSide == nil && !fromReserve):
        // decoupled from both 本月剩余要存 and 存着 (treated as cash outflow from 还能花).
        try ledger.validate()
        XCTAssertEqual(spendable(ledger).depositsApplied, 0)
        XCTAssertEqual(spendable(ledger).remainingSaving, 200_000)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 500_000)
        XCTAssertEqual(spendable(ledger).rawR, 0)

        // YHU-7 explicit `.spendable`: decoupled from both monthly plan and 存着
        ledger.entries[0].savingsSide = .spendable
        try ledger.validate()
        XCTAssertEqual(spendable(ledger).remainingSaving, 200_000)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 500_000)
        XCTAssertEqual(spendable(ledger).rawR, 0)

        // YHU-7 explicit `.savings`: draws full amount from 存着 without offsetting monthly plan
        ledger.entries[0].savingsSide = .savings
        try ledger.validate()
        XCTAssertEqual(spendable(ledger).remainingSaving, 200_000)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 200_000)
        XCTAssertEqual(spendable(ledger).rawR, 300_000)
    }

    func testSharePlanUsesIncomePostedToCashAccounts() {
        var ledger = ledger(cash: 1_000_000, saved: 0)
        ledger.savingRule = .share(20)
        let bank = ledger.accounts[0]
        let investment = Account(name: "基金", kind: .investment, at: opening)
        ledger.accounts.append(investment)
        ledger.entries = [
            Entry(date: now, amount: 500_000, nature: .income, accountID: bank.id, title: "工资"),
            Entry(date: now, amount: 100_000, nature: .income, accountID: investment.id, title: "分红")
        ]

        XCTAssertEqual(spendable(ledger).income, 500_000)
        XCTAssertEqual(spendable(ledger).remainingSaving, 100_000)
        XCTAssertEqual(spendable(ledger).rawR, 1_400_000)
    }

    func testLinkedRecoveriesMatchManualReceiptsAndKeepExplicitLegacyRouting() throws {
        for kind in [PendingRecovery.reimbursement, .split] {
            var ledger = ledger(cash: 1_000_000, saved: 100_000)
            let bank = ledger.accounts[0].id
            var expense = Entry(date: now, amount: 50_000, accountID: bank, title: "垫付")
            expense.pendingRecovery = kind
            let participant = RecoveryParticipant(name: "林", amount: 50_000)
            if kind == .split { expense.personalExpense = 0; expense.recoveryParticipants = [participant] }
            ledger.entries = [expense]
            var manual = ledger
            let manualReceipt = try EntryRecovery.receive(originalID: expense.id, participantID: kind == .split ? participant.id : nil,
                                                         into: bank, in: &manual, now: nextMonth)

            var receipt = Entry(date: nextMonth, amount: 50_000, nature: .unknownIn, accountID: bank, title: "收款")
            // Compare the two ways of recording the same receipt, including drill-down membership.
            receipt.id = manualReceipt.id
            ledger.entries.append(receipt)
            var change = ChangeSet(source: "整理", reason: "关联收款", items: [.linkRefund(refund: receipt.id, original: expense.id)])
            change.createdAt = nextMonth
            try change.apply(to: &ledger)

            XCTAssertNil(ledger.entries.last?.recoveryIntoReserve)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 100_000)
            let linkedValue = Finance.spendableBreakdown(ledger, now: nextMonth)
            XCTAssertEqual(linkedValue.rawR, 900_000)
            XCTAssertEqual(linkedValue.spentEntryIDs, [receipt.id])
            XCTAssertEqual(linkedValue, Finance.spendableBreakdown(manual, now: nextMonth))
            ledger.entries[1].recoveryIntoReserve = true
            ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
            XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 150_000)
            XCTAssertEqual(Finance.spendableBreakdown(ledger, now: nextMonth).rawR, 850_000)
        }
    }

    func testLegacySettlementAdjustmentSurvivesLedgerRoundTrip() throws {
        var ledger = ledger()
        let cycle = CycleSaving(cycleStart: opening, cycleEnd: Dates.parse("2026-11-30")!,
                                income: 800_000, target: 100_000, saved: 75_000)
        ledger.savingHistory = [cycle]
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: LedgerCodec.encode(ledger)) as? [String: Any])
        var history = try XCTUnwrap(object["savingHistory"] as? [[String: Any]])
        history[0]["settlementAdjustment"] = 25_000
        object["savingHistory"] = history

        let legacy = try LedgerCodec.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(legacy.savingHistory.first?.settlementAdjustment, 25_000)
        let reloaded = try LedgerCodec.decode(LedgerCodec.encode(legacy))
        XCTAssertEqual(reloaded.savingHistory.first?.settlementAdjustment, 25_000)
    }

    func testEditingSavingsAfterAReserveInvestmentRestoresTheAmountUsedOnDeletion() throws {
        var ledger = ledger(cash: 500_000, saved: 50_000)
        let investment = Account(name: "余额宝", kind: .investment, at: opening)
        ledger.accounts.append(investment)
        try deposit(50_000, into: investment, exception: .reserve, in: &ledger)
        let id = try XCTUnwrap(ledger.entries.last?.id)

        ledger.setFixedSavingsTotal(30_000, now: now)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 30_000)
        var reloaded = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        try EntryRecovery.delete(id, from: &reloaded, now: now)
        XCTAssertEqual(reloaded.fixedSavingsTotal(now: now), 80_000)
    }

    /// YHU-33: reconciling the balance does not detach the 存着 ledger, so deleting the buy still returns it.
    func testReconcilingAfterAReserveInvestmentStillRestoresItOnDeletion() throws {
        var ledger = ledger(cash: 500_000, saved: 50_000)
        let investment = Account(name: "余额宝", kind: .investment, at: opening)
        ledger.accounts.append(investment)
        try deposit(50_000, into: investment, exception: .reserve, in: &ledger)
        let id = try XCTUnwrap(ledger.entries.last?.id)
        ledger.setFixedSavingsTotal(30_000, now: now)

        try Reconciliation.apply(&ledger, actual: [ledger.accounts[0].id: 450_000], now: now)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 30_000)
        try EntryRecovery.delete(id, from: &ledger, now: now)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 80_000)
    }

    private func deposit(_ amount: Int64, into destination: Account, exception: EntryException? = nil, in ledger: inout Ledger) throws {
        let change = try EntrySaveMapper.makeChange(EntrySaveInput(type: .deposit, amountCents: amount,
            accountID: ledger.accounts[0].id, destinationAccountID: destination.id, date: now, exception: exception), in: ledger, now: now)
        try change.apply(to: &ledger)
    }

}
