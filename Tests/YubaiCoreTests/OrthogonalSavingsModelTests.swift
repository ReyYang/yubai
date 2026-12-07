import Foundation
import XCTest
@testable import YubaiCore

/// YHU-7: two-layer orthogonal savings model (accounts vs cash ownership),
/// hard seal + Plan B shortfall resolution, investment decoupling, cold-start
/// first-cycle skip, home salary status, and `.share` preservation.
final class OrthogonalSavingsModelTests: XCTestCase {
    private let opening = Dates.parse("2026-11-01 00:00:00")!
    private let now = Dates.parse("2026-11-20 12:00:00")!
    private let nextMonth = Dates.parse("2026-12-01 12:00:00")!
    private let thirdMonth = Dates.parse("2027-01-01 12:00:00")!

    private func d(_ text: String) -> Date { Dates.parse(text)! }

    private func baseLedger(cash: Int64 = 8_000_000, saved: Int64 = 6_500_000,
                            monthlyTarget: Int64 = 500_000, investment: Int64 = 2_000_000) -> (Ledger, bankA: Account, bankB: Account, fixedDeposit: Account, invest: Account) {
        var ledger = Ledger()
        let bankA = Account(name: "招行储蓄", kind: .bank, balance: cash, at: opening)
        let bankB = Account(name: "工行储蓄", kind: .bank, balance: 0, at: opening)
        let fixedDeposit = Account(name: "定期存单", kind: .bank, balance: 0, at: opening)
        let invest = Account(name: "基金账户", kind: .investment, balance: investment, at: opening)
        ledger.accounts = [bankA, bankB, fixedDeposit, invest]
        ledger.cycleAnchor = .calendarMonth
        ledger.fixedSavings = saved
        ledger.savingRule = .fixed(monthlyTarget)
        return (ledger, bankA, bankB, fixedDeposit, invest)
    }

    // MARK: 1. Rule 1 — Cash-to-cash transfers have zero side effects

    func testCashToCashAndFixedDepositTransfersHaveZeroSideEffects() throws {
        var (ledger, bankA, bankB, fixedDeposit, _) = baseLedger()
        let before = Finance.funds(ledger, now: now)
        XCTAssertEqual(before.cash, 8_000_000)
        XCTAssertEqual(before.fixedSavingsTotal, 6_500_000)
        XCTAssertEqual(before.spendable.remainingSaving, 500_000)
        XCTAssertEqual(before.spendable.rawR, 1_000_000)

        for dest in [bankB, fixedDeposit] {
            let change = try EntrySaveMapper.makeChange(
                EntrySaveInput(type: .transfer, amountCents: 1_500_000, purpose: "转存",
                               accountID: bankA.id, destinationAccountID: dest.id, date: now),
                in: ledger, now: now
            )
            try change.apply(to: &ledger)
            let after = Finance.funds(ledger, now: now)
            XCTAssertEqual(after.cash, before.cash)
            XCTAssertEqual(after.fixedSavingsTotal, before.fixedSavingsTotal)
            XCTAssertEqual(after.spendable.remainingSaving, before.spendable.remainingSaving)
            XCTAssertEqual(after.spendable.rawR, before.spendable.rawR)
            XCTAssertEqual(after.available, before.available)
        }
    }

    // MARK: 2. Rule 2 — Manual putBack allocation (.cyclePlan vs .extra) and windfall income

    func testManualPutBackCyclePlanVsExtraAndZeroRemainingDefault() throws {
        let (initial, _, _, _, _) = baseLedger()
        XCTAssertTrue(Reserve.needsPutBackAllocationChoice(initial, now: now))

        // Option 1: 计入本月计划 — 2,000 into plan
        var planLedger = initial
        let planPreview = Reserve.transferPreview(planLedger, direction: .putBack, amount: 200_000, allocation: .cyclePlan, now: now)
        XCTAssertTrue(planPreview.valid)
        XCTAssertEqual(planPreview.savedAfter, 6_700_000)
        XCTAssertEqual(planPreview.remainingSavingAfter, 300_000)
        XCTAssertEqual(planPreview.availableAfter, 1_000_000)

        let planTransfer = try Reserve.transfer(.putBack, amount: 200_000, allocation: .cyclePlan, in: &planLedger, now: now)
        XCTAssertTrue(planTransfer.countsTowardPlan)
        let midPlan = Finance.funds(planLedger, now: now)
        XCTAssertEqual(midPlan.fixedSavingsTotal, 6_700_000)
        XCTAssertEqual(midPlan.spendable.remainingSaving, 300_000)
        XCTAssertEqual(midPlan.spendable.rawR, 1_000_000)

        Savings.closeCycles(&planLedger, now: nextMonth)
        planLedger = try LedgerCodec.decode(LedgerCodec.encode(planLedger))
        XCTAssertEqual(planLedger.fixedSavingsTotal(now: nextMonth), 7_000_000)
        XCTAssertEqual(planLedger.savingHistory.last?.saved, 500_000)
        XCTAssertEqual(planLedger.savingHistory.last?.depositsApplied, 200_000)
        XCTAssertNil(planLedger.savingHistory.last?.shortfall)

        // Option 2: 额外存入 — 2,000 extra on top of plan
        var extraLedger = initial
        let extraTransfer = try Reserve.transfer(.putBack, amount: 200_000, allocation: .extra, in: &extraLedger, now: now)
        XCTAssertFalse(extraTransfer.countsTowardPlan)
        let midExtra = Finance.funds(extraLedger, now: now)
        XCTAssertEqual(midExtra.fixedSavingsTotal, 6_700_000)
        XCTAssertEqual(midExtra.spendable.remainingSaving, 500_000)
        XCTAssertEqual(midExtra.spendable.rawR, 800_000)

        Savings.closeCycles(&extraLedger, now: nextMonth)
        XCTAssertEqual(extraLedger.fixedSavingsTotal(now: nextMonth), 7_200_000)
        XCTAssertEqual(extraLedger.savingHistory.last?.saved, 500_000)
        XCTAssertNil(extraLedger.savingHistory.last?.shortfall)

        // Excess above remainingSaving acts as extra savings; once remaining == 0, defaults to .extra
        var overPlanLedger = initial
        try Reserve.transfer(.putBack, amount: 700_000, allocation: .cyclePlan, in: &overPlanLedger, now: now)
        let afterOver = Finance.funds(overPlanLedger, now: now)
        XCTAssertEqual(afterOver.fixedSavingsTotal, 7_200_000)
        XCTAssertEqual(afterOver.spendable.remainingSaving, 0)
        XCTAssertEqual(afterOver.spendable.rawR, 800_000)
        XCTAssertFalse(Reserve.needsPutBackAllocationChoice(overPlanLedger, now: now))

        // Remaining is now 0: even passing `.cyclePlan` stores as `.extra`
        let extraWhenZero = try Reserve.transfer(.putBack, amount: 100_000, allocation: .cyclePlan, in: &overPlanLedger, now: now)
        XCTAssertNil(extraWhenZero.allocation)
        XCTAssertFalse(extraWhenZero.countsTowardPlan)
        XCTAssertEqual(Finance.funds(overPlanLedger, now: now).fixedSavingsTotal, 7_300_000)
        XCTAssertEqual(Finance.funds(overPlanLedger, now: now).spendable.rawR, 700_000)
    }

    func testWindfallIncomeIntoFixedSavingsDoesNotOffsetMonthlyPlan() throws {
        var (ledger, bankA, _, _, _) = baseLedger()
        let change = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .income, amountCents: 300_000, purpose: "年终奖", category: "工资奖金",
                           accountID: bankA.id, date: now, keepInFixedSavings: true),
            in: ledger, now: now
        )
        try change.apply(to: &ledger)
        let after = Finance.funds(ledger, now: now)
        XCTAssertEqual(after.cash, 8_300_000)
        XCTAssertEqual(after.fixedSavingsTotal, 6_800_000)
        XCTAssertEqual(after.spendable.remainingSaving, 500_000)
        XCTAssertEqual(after.spendable.depositsApplied, 0)
        XCTAssertEqual(after.spendable.rawR, 1_000_000)
    }

    // MARK: 3. Rule 3 — Investment buy & redemption decoupled from saving

    func testInvestmentBuyAndRedemptionExplicitSourceAndDestination() throws {
        for buyType in [EntryType.deposit, .transfer] {
            // 1. Buy 5,000 从存着出
            var (fromReserveLedger, bankA, _, _, invest) = baseLedger()
            let buyFromReserve = try EntrySaveMapper.makeChange(
                EntrySaveInput(type: buyType, amountCents: 500_000, purpose: "买入基金",
                               accountID: bankA.id, destinationAccountID: invest.id, date: now, exception: .reserve),
                in: fromReserveLedger, now: now
            )
            try buyFromReserve.apply(to: &fromReserveLedger)
            let afterReserveBuy = Finance.funds(fromReserveLedger, now: now)
            XCTAssertEqual(afterReserveBuy.cash, 7_500_000)
            XCTAssertEqual(afterReserveBuy.investments, 2_500_000)
            XCTAssertEqual(afterReserveBuy.fixedSavingsTotal, 6_000_000)
            XCTAssertEqual(afterReserveBuy.spendable.remainingSaving, 500_000, "Investment buy never offsets monthly saving")
            XCTAssertEqual(afterReserveBuy.spendable.rawR, 1_000_000)

            // Rejects buying from reserve beyond 存着
            let overdraw = try EntrySaveMapper.makeChange(
                EntrySaveInput(type: buyType, amountCents: 6_000_001, purpose: "超额买入",
                               accountID: bankA.id, destinationAccountID: invest.id, date: now, exception: .reserve),
                in: fromReserveLedger, now: now
            )
            XCTAssertThrowsError(try overdraw.apply(to: &fromReserveLedger)) {
                XCTAssertEqual($0 as? YubaiError, .invalid("存着的钱不够。"))
            }

            // 2. Buy 5,000 从还能花出
            var (fromSpendableLedger, bank2, _, _, invest2) = baseLedger()
            let buyFromSpendable = try EntrySaveMapper.makeChange(
                EntrySaveInput(type: buyType, amountCents: 500_000, purpose: "定投",
                               accountID: bank2.id, destinationAccountID: invest2.id, date: now, exception: nil),
                in: fromSpendableLedger, now: now
            )
            try buyFromSpendable.apply(to: &fromSpendableLedger)
            let afterSpendableBuy = Finance.funds(fromSpendableLedger, now: now)
            XCTAssertEqual(afterSpendableBuy.cash, 7_500_000)
            XCTAssertEqual(afterSpendableBuy.investments, 2_500_000)
            XCTAssertEqual(afterSpendableBuy.fixedSavingsTotal, 6_500_000)
            XCTAssertEqual(afterSpendableBuy.spendable.remainingSaving, 500_000, "Investment buy never offsets monthly saving")
            XCTAssertEqual(afterSpendableBuy.spendable.rawR, 500_000)
        }

        // 3. Redeem 3,000 回存着 vs 进还能花 (both transfer and explicit investSell)
        var (redeemLedger, bankA, _, _, invest) = baseLedger()
        let toReserve = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 300_000, purpose: "赎回回存着",
                           accountID: invest.id, destinationAccountID: bankA.id, date: now, keepInFixedSavings: true),
            in: redeemLedger, now: now
        )
        try toReserve.apply(to: &redeemLedger)
        let afterToReserve = Finance.funds(redeemLedger, now: now)
        XCTAssertEqual(afterToReserve.cash, 8_300_000)
        XCTAssertEqual(afterToReserve.investments, 1_700_000)
        XCTAssertEqual(afterToReserve.fixedSavingsTotal, 6_800_000)
        XCTAssertEqual(afterToReserve.spendable.remainingSaving, 500_000)
        XCTAssertEqual(afterToReserve.spendable.rawR, 1_000_000)

        let toSpendable = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 200_000, purpose: "赎回进还能花",
                           accountID: invest.id, destinationAccountID: bankA.id, date: now, keepInFixedSavings: false),
            in: redeemLedger, now: now
        )
        try toSpendable.apply(to: &redeemLedger)
        let afterToSpendable = Finance.funds(redeemLedger, now: now)
        XCTAssertEqual(afterToSpendable.cash, 8_500_000)
        XCTAssertEqual(afterToSpendable.investments, 1_500_000)
        XCTAssertEqual(afterToSpendable.fixedSavingsTotal, 6_800_000)
        XCTAssertEqual(afterToSpendable.spendable.rawR, 1_200_000)

        // Explicit `.investSell` with `keepInFixedSavings: true`
        let investSellToReserve = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 100_000, purpose: "基金赎回",
                           accountID: bankA.id, destinationAccountID: invest.id, date: now,
                           recordedNature: .investSell, keepInFixedSavings: true),
            in: redeemLedger, now: now
        )
        try investSellToReserve.apply(to: &redeemLedger)
        let afterInvestSell = Finance.funds(redeemLedger, now: now)
        XCTAssertEqual(afterInvestSell.cash, 8_600_000)
        XCTAssertEqual(afterInvestSell.investments, 1_400_000)
        XCTAssertEqual(afterInvestSell.fixedSavingsTotal, 6_900_000)
        XCTAssertEqual(afterInvestSell.spendable.rawR, 1_200_000)
    }

    // MARK: 4. Rule 4 — Hard seal & Plan B shortfall resolution + reconciliation deficit

    func testHardSealAndPlanBShortfallMakeUpAndForgive() throws {
        // Worked scenario: income 15,000 / target 5,000 / spent 12,000 → cash 3,000
        var ledger = Ledger()
        let bank = Account(name: "工资卡", kind: .bank, balance: 0, at: opening)
        ledger.accounts = [bank]
        ledger.cycleAnchor = .calendarMonth
        ledger.fixedSavings = 0
        ledger.savingRule = .fixed(500_000)
        ledger.entries = [
            Entry(date: d("2026-11-05 09:00:00"), amount: 1_500_000, nature: .income, accountID: bank.id, title: "工资"),
            Entry(date: d("2026-11-15 12:00:00"), amount: 1_200_000, nature: .expense, accountID: bank.id, title: "消费"),
        ]

        // Mid-cycle: overspent 2,000, target stays 5,000
        let mid = Finance.spendableBreakdown(ledger, now: now)
        XCTAssertEqual(mid.rawR, -200_000)
        XCTAssertEqual(mid.deficit, 200_000)
        XCTAssertEqual(mid.headlineTitle, "超支")
        XCTAssertEqual(mid.remainingSaving, 500_000)
        XCTAssertEqual(mid.savingCovered, 300_000)
        XCTAssertEqual(mid.rows.reduce(0) { $0 + $1.amount }, mid.rawR)

        // Close cycle: merge covered 3,000 (存着 <= cash 3,000), expose 2,000 shortfall offer
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 300_000)
        XCTAssertLessThanOrEqual(ledger.fixedSavingsTotal(now: nextMonth), Finance.funds(ledger, now: nextMonth).cash)
        XCTAssertEqual(ledger.savingHistory.last?.saved, 300_000)
        XCTAssertEqual(ledger.savingHistory.last?.shortfall, 200_000)

        let offer = try XCTUnwrap(Reserve.topupOffer(ledger, now: nextMonth))
        XCTAssertEqual(offer.amount, 200_000)
        XCTAssertEqual(offer.shortfallAmount, 200_000)
        XCTAssertEqual(offer.withdrawalAmount, 0)
        XCTAssertTrue(HomeButler.queue(ledger, now: nextMonth).contains(.savingsTopup(offer)))

        // Branch A: 下期补齐 (5,000 + 2,000 = 7,000)
        var makeUp = ledger
        makeUp.entries.append(Entry(date: nextMonth, amount: 1_500_000, nature: .income, accountID: bank.id, title: "12月工资"))
        let beforeMakeUp = Finance.spendableBreakdown(makeUp, now: nextMonth)
        XCTAssertEqual(beforeMakeUp.plannedSaving, 500_000)
        XCTAssertEqual(beforeMakeUp.rawR, 1_000_000)

        try Reserve.resolveTopup(offer, choice: .makeUpNextCycle, in: &makeUp, now: nextMonth)
        XCTAssertNil(Reserve.topupOffer(makeUp, now: nextMonth))
        let afterMakeUp = Finance.spendableBreakdown(makeUp, now: nextMonth)
        XCTAssertEqual(afterMakeUp.plannedSaving, 700_000)
        XCTAssertEqual(afterMakeUp.remainingSaving, 700_000)
        XCTAssertEqual(afterMakeUp.rawR, 800_000, "Next cycle spendable decreases by 2,000")

        // Close Cycle 2 with enough cash to satisfy 7,000 → Cycle 3 returns to 5,000
        makeUp.entries.append(Entry(date: d("2026-12-15 12:00:00"), amount: 500_000, nature: .expense, accountID: bank.id, title: "消费"))
        Savings.closeCycles(&makeUp, now: thirdMonth)
        makeUp = try LedgerCodec.decode(LedgerCodec.encode(makeUp))
        XCTAssertEqual(makeUp.fixedSavingsTotal(now: thirdMonth), 1_000_000)
        XCTAssertNil(makeUp.savingHistory.last?.shortfall)
        XCTAssertNil(Reserve.topupOffer(makeUp, now: thirdMonth))
        XCTAssertEqual(Finance.spendableBreakdown(makeUp, now: thirdMonth).plannedSaving, 500_000)

        // Branch B: 本期认亏 (shortfall waived permanently, next cycle stays 5,000)
        var forgive = ledger
        try Reserve.resolveTopup(offer, choice: .forgive, in: &forgive, now: nextMonth)
        forgive = try LedgerCodec.decode(LedgerCodec.encode(forgive))
        XCTAssertNil(Reserve.topupOffer(forgive, now: nextMonth))
        XCTAssertNil(Reserve.topupOffer(forgive, now: thirdMonth))
        XCTAssertEqual(Finance.spendableBreakdown(forgive, now: nextMonth).plannedSaving, 500_000)
    }

    func testReconciliationDeficitLeavesSavingsUntouchedAndReportsOverspend() throws {
        var (ledger, bankA, _, _, _) = baseLedger(cash: 7_000_000, saved: 6_500_000, monthlyTarget: 0)
        try Reconciliation.apply(&ledger, actual: [bankA.id: 6_000_000], now: now)
        let after = Finance.funds(ledger, now: now)
        XCTAssertEqual(after.cash, 6_000_000)
        XCTAssertEqual(after.fixedSavingsTotal, 6_500_000, "Reconciliation deficit never touches 存着")
        XCTAssertEqual(after.spendable.rawR, -500_000)
        XCTAssertTrue(after.spendable.showsSpendableDeficit)
    }

    // MARK: 5. Cold-start onboarding, HomeSalaryStatus, and .share bug fixes

    func testColdStartOnboardingCreditDebtTriggerAndFirstCycleSkip() throws {
        let accounts: [Accounts.Draft] = [
            .init(name: "储蓄卡", kind: .bank, balance: 600_000),
            .init(name: "信用卡", kind: .credit, balance: -300_000),
        ]
        // 流动现金 6,000 − 信用欠款 3,000 = 3,000 <= 5,000 → trigger!
        XCTAssertEqual(Onboarding.netLiquidCash(for: accounts), 300_000)
        XCTAssertTrue(Onboarding.needsFirstCycleSavingChoice(accounts: accounts, saving: 500_000))
        XCTAssertFalse(Onboarding.needsFirstCycleSavingChoice(accounts: accounts, saving: 200_000))
        XCTAssertFalse(Onboarding.needsFirstCycleSavingChoice(accounts: accounts, saving: 0))

        var ledger = Ledger()
        let onboardAt = d("2026-11-23 12:00:00")
        try Onboarding.finish(day: 10, takeHome: 1_500_000, saving: 500_000, accounts: accounts,
                              startSavingNextCycle: true, in: &ledger, now: onboardAt)
        XCTAssertTrue(ledger.cycleCovers.isEmpty, "Must not reuse CycleCover")
        XCTAssertEqual(ledger.savingRule, .fixed(500_000))
        XCTAssertEqual(ledger.skippedSavingCycleStart, d("2026-11-10"))

        // First cycle: planned saving is 0, no false salary-due alert
        let first = Finance.spendableBreakdown(ledger, now: onboardAt)
        XCTAssertEqual(first.plannedSaving, 0)
        XCTAssertEqual(first.remainingSaving, 0)
        XCTAssertEqual(first.rawR, 300_000)
        XCTAssertFalse(HomeSalaryStatus.make(ledger, now: onboardAt).isDue)

        // Round-trip persistence preserves skip marker
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        XCTAssertEqual(ledger.skippedSavingCycleStart, d("2026-11-10"))

        // Late payday on Dec 12 (salary overdue & overspent): HomeSalaryStatus reports due!
        let latePayday = d("2026-12-12 12:00:00")
        ledger.entries.append(Entry(date: d("2026-12-01 12:00:00"), amount: 400_000, accountID: ledger.accounts[0].id, title: "消费"))
        XCTAssertTrue(Finance.spendableBreakdown(ledger, now: latePayday).showsSpendableDeficit)
        XCTAssertTrue(HomeSalaryStatus.make(ledger, now: latePayday).isDue, "Overdue payday must trigger even while overspent")
        // Still in first cycle before salary arrives → plannedSaving stays 0
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: latePayday).plannedSaving, 0)

        // Confirm Dec salary on Dec 12 → enters new cycle, skip marker automatically expires!
        let due = try XCTUnwrap(Payday.due(in: ledger, now: latePayday))
        try Payday.confirm(due, amount: 1_500_000, extraToSavings: false, accountID: nil, in: &ledger, now: latePayday)
        Savings.closeCycles(&ledger, now: latePayday)
        XCTAssertFalse(HomeSalaryStatus.make(ledger, now: latePayday).isDue)
        XCTAssertNil(ledger.savingHistory.last?.shortfall, "Skipped first cycle must not create a shortfall")
        let second = Finance.spendableBreakdown(ledger, now: latePayday)
        XCTAssertEqual(second.cycleStart, d("2026-12-12"))
        XCTAssertEqual(second.plannedSaving, 500_000)
        XCTAssertEqual(second.remainingSaving, 500_000)
    }

    func testShareModePreservesPaydayAnchorAndSavingSheetUpdate() throws {
        var ledger = Ledger()
        let bank = Account(name: "工资卡", kind: .bank, balance: 1_000_000, at: opening)
        ledger.accounts = [bank]
        try Payday.configure(day: 10, amount: 1_850_000, accountID: bank.id, in: &ledger, now: now)
        ledger.savingRule = .fixed(370_000)

        ledger.switchSavingMode(sharing: true)
        XCTAssertEqual(ledger.savingRule, .share(20))
        XCTAssertEqual(ledger.cycleAnchor, .payday)

        // Saving the unchanged computed target keeps `.share(20)` instead of overwriting to `.fixed`
        let current = SettingsSummary.savingTarget(in: ledger, now: now)
        XCTAssertEqual(current, 370_000)
        try SettingsSummary.updateSavingAmount(current, in: &ledger, now: now)
        XCTAssertEqual(ledger.savingRule, .share(20))

        // Selecting 10% chip updates to `.share(10)` without clobbering mode
        try SettingsSummary.updateSavingAmount(185_000, in: &ledger, now: now)
        XCTAssertEqual(ledger.savingRule, .share(10))

        // Setting 0 turns saving off cleanly
        try SettingsSummary.updateSavingAmount(0, in: &ledger, now: now)
        XCTAssertEqual(ledger.savingRule, .fixed(0))
    }

    // MARK: 6. Legacy archive decoding & orthogonal assets snapshot

    func testLegacyArchiveAndAssetsCashOwnership() throws {
        var (ledger, bankA, _, _, invest) = baseLedger()
        var legacyBuy = Entry(date: now, amount: 100_000, nature: .investBuy, accountID: bankA.id, title: "旧申购")
        legacyBuy.otherAccountID = invest.id
        ledger.entries = [legacyBuy]
        ledger.savingHistory = [CycleSaving(cycleStart: d("2026-10-01"), cycleEnd: d("2026-10-31"),
                                            income: 1_000_000, target: 500_000, saved: 300_000)]
        ledger.savingsTransfers = [SavingsTransfer(id: UUID(), date: now, cycleStart: opening,
                                                   direction: .putBack, amount: 50_000, fromSetAside: 0)]

        // Strip newly introduced optional keys to simulate a pre-YHU-7 archive
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: LedgerCodec.encode(ledger)) as? [String: Any])
        json.removeValue(forKey: "skippedSavingCycleStart")
        let decoded = try LedgerCodec.decode(JSONSerialization.data(withJSONObject: json))
        try decoded.validate()
        XCTAssertNil(decoded.skippedSavingCycleStart)
        XCTAssertNil(decoded.savingHistory.first?.shortfall)
        XCTAssertNil(decoded.savingsTransfers.first?.allocation)
        XCTAssertNil(Reserve.topupOffer(decoded, now: now), "Legacy CycleSaving without shortfall does not retroactively trigger")

        let assets = OverviewAnalytics.assets(in: decoded, now: now)
        let funds = Finance.funds(decoded, now: now)
        XCTAssertEqual(assets.cashOwnership.totalCash, funds.cash)
        XCTAssertEqual(assets.cashOwnership.saved, funds.fixedSavingsTotal)
        XCTAssertEqual(assets.cashOwnership.remainingSaving, funds.spendable.remainingSaving)
        XCTAssertEqual(assets.cashOwnership.spendableRaw, funds.spendable.rawR)
        XCTAssertEqual(assets.cashOwnership.investmentsTotal, funds.investments)
    }

    func testLegacyInvestBuyPreservesHistoricalSavingsWhileExplicitSavingsSideDecouplesAndSurvivesEdit() throws {
        // 1. Pre-YHU-7 closed historical cycle: `investBuy` with `savingsSide == nil` preserves historical excess replay without jumping 存着
        let octStart = d("2026-10-01 00:00:00")
        let octEnd = d("2026-10-31 00:00:00")
        var (legacy, bankA, _, _, invest) = baseLedger(cash: 8_000_000, saved: 6_500_000, monthlyTarget: 500_000)
        legacy.accounts[0].anchorDate = octStart
        var octCycle = CycleSaving(cycleStart: octStart, cycleEnd: octEnd, income: 1_500_000, target: 500_000, saved: 500_000)
        octCycle.depositsApplied = 500_000
        legacy.savingHistory = [octCycle]
        var closedLegacyBuy = Entry(date: d("2026-10-15 12:00:00"), amount: 700_000, nature: .investBuy, accountID: bankA.id, title: "旧申购")
        closedLegacyBuy.otherAccountID = invest.id
        // An imported/legacy `investBuy` in the current OPEN cycle (e.g. 微信零钱通 52.92) must NEVER offset 本月剩余要存 or 复盘攒下.
        let openCycleImport = Entry(date: now, amount: 5_292, nature: .investBuy, accountID: bankA.id, title: "零钱通")
        legacy.entries = [closedLegacyBuy, openCycleImport]
        var legacyDecoded = try LedgerCodec.decode(LedgerCodec.encode(legacy))
        XCTAssertNil(legacyDecoded.entries[0].savingsSide)
        XCTAssertEqual(legacyDecoded.fixedSavingsTotal(now: now), 6_300_000, "Pre-YHU-7 closed-cycle investBuy keeps historical replay without jumping 存着")
        XCTAssertEqual(Finance.spendableBreakdown(legacyDecoded, now: now).depositsApplied, 0, "Open-cycle investBuy never inflates 复盘攒下")
        XCTAssertEqual(Finance.spendableBreakdown(legacyDecoded, now: now).remainingSaving, 500_000, "Open-cycle investBuy never reduces 本月剩余要存")
        // Closing the current cycle under YHU-7 (`orthogonalModel == true`) must not retroactively deduct the open-cycle 52.92 from 存着.
        Savings.closeCycles(&legacyDecoded, now: nextMonth)
        XCTAssertEqual(legacyDecoded.savingHistory.last?.orthogonalModel, true)
        XCTAssertEqual(legacyDecoded.fixedSavingsTotal(now: nextMonth), 6_800_000)

        // 2. New YHU-7 buy via `EntrySaveInput.savingsSide`: `.savings` vs `.spendable` round-trip and edit preservation
        var (modern, mBank, _, _, mInvest) = baseLedger(cash: 8_000_000, saved: 6_500_000, monthlyTarget: 500_000)
        let buySavings = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 500_000, purpose: "买入基金",
                           accountID: mBank.id, destinationAccountID: mInvest.id, date: now, savingsSide: .savings),
            in: modern, now: now
        )
        try buySavings.apply(to: &modern)
        modern = try LedgerCodec.decode(LedgerCodec.encode(modern))
        XCTAssertEqual(modern.entries.last?.savingsSide, .savings)
        XCTAssertEqual(modern.fixedSavingsTotal(now: now), 6_000_000)
        XCTAssertEqual(Finance.spendableBreakdown(modern, now: now).remainingSaving, 500_000)
        XCTAssertEqual(Finance.spendableBreakdown(modern, now: now).rawR, 1_000_000)

        // Editing keeps `savingsSide` intact when `keepsRoute == true`
        let buyID = try XCTUnwrap(modern.entries.last?.id)
        var editInput = EntrySaveInput(type: .transfer, amountCents: 400_000, purpose: "改金额",
                                       accountID: mBank.id, destinationAccountID: mInvest.id, date: now)
        editInput.keepsRoute = true
        try EntrySaveMapper.edit(buyID, input: editInput, in: &modern, now: now)
        XCTAssertEqual(modern.entries.first { $0.id == buyID }?.savingsSide, .savings)
        XCTAssertEqual(modern.fixedSavingsTotal(now: now), 6_100_000)

        // Redemption with explicit `savingsSide: .savings` returns to 存着
        let redeemSavings = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 300_000, purpose: "赎回",
                           accountID: mInvest.id, destinationAccountID: mBank.id, date: now, savingsSide: .savings),
            in: modern, now: now
        )
        try redeemSavings.apply(to: &modern)
        XCTAssertEqual(modern.entries.last?.savingsSide, .savings)
        XCTAssertEqual(modern.fixedSavingsTotal(now: now), 6_400_000)
        XCTAssertEqual(Finance.spendableBreakdown(modern, now: now).remainingSaving, 500_000)
    }

    func testFixedIncomeSavingsPlanCreditsPlanWhileUnknownBalanceCloseDoesNotEmitShortfall() throws {
        // 1. Fixed income plan (`planID != nil`, `intoFixedSavings == true`) still fulfills monthly plan
        var (ledger, bankA, _, _, _) = baseLedger(cash: 8_000_000, saved: 6_500_000, monthlyTarget: 500_000)
        var plan = Plan(title: "公积金", amount: 500_000, dueDate: now, inflow: true, nature: .income, intoFixedSavings: true)
        plan.accountID = bankA.id
        ledger.plans = [plan]
        let settle = try FixedFlows.settle(planID: plan.id, occurrence: now, in: ledger, now: now)
        try settle.apply(to: &ledger)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: now).remainingSaving, 0)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 7_000_000)

        // 2. Ledger without known opening balance (`!offersFormula`) must not emit a fake shortfall on close
        var unknown = Ledger()
        var wallet = Account(name: "现金", kind: .cash, at: opening)
        wallet.reconciled = false
        unknown.accounts = [wallet]
        unknown.cycleAnchor = .calendarMonth
        unknown.savingRule = .fixed(500_000)
        unknown.entries = [Entry(date: d("2026-11-10 12:00:00"), amount: 100_000, accountID: wallet.id, title: "午餐")]
        XCTAssertFalse(Finance.spendableBreakdown(unknown, now: now).offersFormula)
        Savings.closeCycles(&unknown, now: nextMonth)
        XCTAssertNil(unknown.savingHistory.last?.shortfall)
        XCTAssertNil(Reserve.topupOffer(unknown, now: nextMonth))
    }
}
