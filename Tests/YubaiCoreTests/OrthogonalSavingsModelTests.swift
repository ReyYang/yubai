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

    // MARK: 2. Rule 2 — Manual putBack is independent of 本月先攒 (YHU-8) and windfall income

    func testManualPutBackAlwaysCapsAtSpendableAndNeverOffsetsMonthlyPlan() throws {
        let (initial, _, _, _, _) = baseLedger()
        XCTAssertFalse(Reserve.needsPutBackAllocationChoice(initial, now: now))

        // Manual putBack (even if a legacy caller passes `.cyclePlan`) moves cash from 还能花 into 存着
        // without reducing 本月先攒.
        var ledger = initial
        let preview = Reserve.transferPreview(ledger, direction: .putBack, amount: 200_000, allocation: .cyclePlan, now: now)
        XCTAssertTrue(preview.valid)
        XCTAssertEqual(preview.savedAfter, 6_700_000)
        XCTAssertEqual(preview.remainingSavingAfter, 500_000)
        XCTAssertEqual(preview.availableAfter, 800_000)

        let transfer = try Reserve.transfer(.putBack, amount: 200_000, allocation: .cyclePlan, in: &ledger, now: now)
        XCTAssertFalse(transfer.countsTowardPlan)
        XCTAssertNil(transfer.allocation)
        let mid = Finance.funds(ledger, now: now)
        XCTAssertEqual(mid.fixedSavingsTotal, 6_700_000)
        XCTAssertEqual(mid.spendable.remainingSaving, 500_000)
        XCTAssertEqual(mid.spendable.rawR, 800_000)

        // Cannot putBack more than current 还能花 (800,000), even though 还能花 + 先攒 = 1,300,000
        XCTAssertFalse(Reserve.transferPreview(ledger, direction: .putBack, amount: 800_001, allocation: .cyclePlan, now: now).valid)
        XCTAssertThrowsError(try Reserve.transfer(.putBack, amount: 800_001, allocation: .cyclePlan, in: &ledger, now: now)) {
            XCTAssertEqual($0 as? YubaiError, .invalid("还能花的金额不够。"))
        }

        // YHU-33: a legacy archive's open-cycle `.cyclePlan` put-back still offsets its own cycle's plan,
        // so 还能花 is not reduced twice (once by 存着, once by 本月先攒).
        var legacyOpen = initial
        legacyOpen.savingsTransfers = [SavingsTransfer(id: UUID(), date: now, cycleStart: opening,
                                                       direction: .putBack, amount: 200_000, fromSetAside: 0, allocation: .cyclePlan)]
        let legacyDecoded = try LedgerCodec.decode(LedgerCodec.encode(legacyOpen))
        XCTAssertTrue(legacyDecoded.savingsTransfers[0].countsTowardPlan)
        XCTAssertEqual(Finance.spendableBreakdown(legacyDecoded, now: now).remainingSaving, 300_000)
        XCTAssertEqual(Finance.spendableBreakdown(legacyDecoded, now: now).rawR, 1_000_000)

        // Closing cycle merges full 500,000 on top of manual 200,000 → 7,200,000, and exposes 800,000 leftover
        Savings.closeCycles(&ledger, now: nextMonth)
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 7_200_000)
        XCTAssertEqual(ledger.savingHistory.last?.saved, 500_000)
        XCTAssertNil(ledger.savingHistory.last?.depositsApplied)
        XCTAssertNil(ledger.savingHistory.last?.shortfall)
        XCTAssertEqual(Savings.pendingLeftover(in: ledger)?.unspent, 800_000)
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
        legacy.accounts[0].anchorDate = octStart; legacy.accounts[0].openingDate = octStart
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

    func testFixedIncomeSavingsPlanDoesNotOffsetPlanAndUnknownBalanceCloseEmitsNoShortfall() throws {
        // 1. YHU-8: Fixed income plan (`planID != nil`, `intoFixedSavings == true`) goes straight into 存着 without offsetting 本月先攒
        var (ledger, bankA, _, _, _) = baseLedger(cash: 8_000_000, saved: 6_500_000, monthlyTarget: 500_000)
        let before = Finance.spendableBreakdown(ledger, now: now)
        var plan = Plan(title: "公积金", amount: 500_000, dueDate: now, inflow: true, nature: .income, intoFixedSavings: true)
        plan.accountID = bankA.id
        ledger.plans = [plan]
        let settle = try FixedFlows.settle(planID: plan.id, occurrence: now, in: ledger, now: now)
        try settle.apply(to: &ledger)
        let after = Finance.spendableBreakdown(ledger, now: now)
        XCTAssertEqual(after.remainingSaving, 500_000)
        XCTAssertEqual(after.rawR, before.rawR)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 7_000_000)

        // 2. Ledger without known opening balance (`!offersFormula`) emits neither shortfall nor leftover prompt on close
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
        XCTAssertNil(Savings.pendingLeftover(in: unknown))
    }

    // MARK: 7. YHU-8 — Unified cycle settlement (reserve truncation, surplus leftover, queue priority, multi-cycle gap)

    func testHeavyOverspendTruncatesPriorReserveAndCombinesTotalShortfall() throws {
        // Owner confirmed scenario: 存着 6,000 + 先攒 3,000 = 9,000; 期末净现金 5,000 → 截断老存着到 5,000, 总缺口 4,000
        for seedViaTransfer in [false, true] {
            var ledger = Ledger()
            let bank = Account(name: "工资卡", kind: .bank, balance: 900_000, at: opening)
            ledger.accounts = [bank]
            ledger.cycleAnchor = .calendarMonth
            ledger.savingRule = .fixed(300_000)
            if seedViaTransfer {
                // Ensure truncation works even when raw `ledger.fixedSavings == 0` and all 6,000 came from SavingsTransfer.
                ledger.fixedSavings = 0
                try Reserve.transfer(.putBack, amount: 600_000, in: &ledger, now: d("2026-11-02 10:00:00"))
            } else {
                ledger.fixedSavings = 600_000
            }
            ledger.entries.append(Entry(date: d("2026-11-15 12:00:00"), amount: 400_000, accountID: bank.id, title: "大额消费"))
            let preClose = d("2026-12-01 00:00:00").addingTimeInterval(-0.001)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: preClose), 600_000)
            XCTAssertEqual(Finance.spendableBreakdown(ledger, now: now).rawR, -400_000)

            Savings.closeCycles(&ledger, now: nextMonth)
            ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
            try ledger.validate()

            XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 500_000, "老存着按净现金截断至 5,000")
            XCTAssertLessThanOrEqual(ledger.fixedSavingsTotal(now: nextMonth), Finance.funds(ledger, now: nextMonth).cash)
            XCTAssertEqual(WeeklyLetter.snapshot(ledger, at: preClose).fixedSavingsTotal(now: preClose), 600_000, "结期前快照保持未截断前的 6,000")

            let record = try XCTUnwrap(ledger.savingHistory.last)
            XCTAssertEqual(record.saved, 0)
            XCTAssertEqual(record.reserveTruncated, 100_000)
            XCTAssertEqual(record.shortfall, 400_000)
            XCTAssertNil(Savings.pendingLeftover(in: ledger))

            let overview = Reserve.overview(ledger, now: nextMonth)
            let truncLine = try XCTUnwrap(overview.lines.first { $0.id.hasPrefix("truncated:") })
            XCTAssertEqual(truncLine.title, "11 月结期冲抵")
            XCTAssertEqual(truncLine.amount, -100_000)
            XCTAssertEqual(truncLine.kind, .adjust)

            let offer = try XCTUnwrap(Reserve.topupOffer(ledger, now: nextMonth))
            XCTAssertEqual(offer.amount, 400_000)
            XCTAssertEqual(offer.shortfallAmount, 400_000)

            // Branch 1: 下期补齐 → next cycle target becomes 3,000 + 4,000 = 7,000 (`paybackSaving = 4,000`)
            var makeUp = ledger
            makeUp.entries.append(Entry(date: nextMonth, amount: 1_000_000, nature: .income, accountID: bank.id, title: "12月工资"))
            try Reserve.resolveTopup(offer, choice: .makeUpNextCycle, in: &makeUp, now: nextMonth)
            let decBreakdown = Finance.spendableBreakdown(makeUp, now: nextMonth)
            XCTAssertEqual(decBreakdown.plannedSaving, 700_000)
            XCTAssertEqual(decBreakdown.paybackSaving, 400_000)
            XCTAssertEqual(decBreakdown.rawR, 300_000)

            // Close Cycle 2 with enough cash → 存着 recovers to 12,000 (= 6,000 + 3,000 + 3,000), Cycle 3 resets to 3,000
            Savings.closeCycles(&makeUp, now: thirdMonth)
            makeUp = try LedgerCodec.decode(LedgerCodec.encode(makeUp))
            try makeUp.validate()
            XCTAssertEqual(makeUp.fixedSavingsTotal(now: thirdMonth), 1_200_000)
            XCTAssertNil(makeUp.savingHistory.last?.shortfall)
            XCTAssertEqual(Finance.spendableBreakdown(makeUp, now: thirdMonth).plannedSaving, 300_000)
            XCTAssertEqual(Finance.spendableBreakdown(makeUp, now: thirdMonth).paybackSaving, 0)

            // Branch 2: 本期认亏 → 存着 stays 5,000, Cycle 2 target stays 3,000
            var forgive = ledger
            try Reserve.resolveTopup(offer, choice: .forgive, in: &forgive, now: nextMonth)
            forgive = try LedgerCodec.decode(LedgerCodec.encode(forgive))
            try forgive.validate()
            XCTAssertEqual(forgive.fixedSavingsTotal(now: nextMonth), 500_000)
            XCTAssertEqual(Finance.spendableBreakdown(forgive, now: nextMonth).plannedSaving, 300_000)
            XCTAssertEqual(Finance.spendableBreakdown(forgive, now: nextMonth).paybackSaving, 0)
            XCTAssertNil(Reserve.topupOffer(forgive, now: thirdMonth))
        }
    }

    func testLightOverspendMergesAvailableCashWithoutTruncatingPriorReserve() throws {
        var (ledger, _, _, _, _) = baseLedger(cash: 850_000, saved: 600_000, monthlyTarget: 300_000)
        Savings.closeCycles(&ledger, now: nextMonth)
        try ledger.validate()
        let record = try XCTUnwrap(ledger.savingHistory.last)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 850_000)
        XCTAssertEqual(record.saved, 250_000)
        XCTAssertNil(record.reserveTruncated)
        XCTAssertEqual(record.shortfall, 50_000)
        XCTAssertNil(Savings.pendingLeftover(in: ledger))
    }

    func testSurplusCloseLeftoverPriorityDelayedSaveAndUndo() throws {
        var ledger = Ledger()
        let bank = Account(name: "工资卡", kind: .bank, balance: 1_020_000, at: opening)
        ledger.accounts = [bank]
        ledger.cycleAnchor = .payday
        let salary = Plan(title: "工资", amount: 1_000_000, dueDate: d("2026-11-01"), frequency: .monthly, inflow: true, nature: .income)
        ledger.plans = [salary]
        ledger.fixedSavings = 650_000
        ledger.savingRule = .fixed(300_000)
        // Take 500 from 存着 mid-cycle so Dec 1 has BOTH a prior withdrawal (priority 1) and leftover (priority 2)
        try Reserve.transfer(.take, amount: 50_000, in: &ledger, now: d("2026-11-10 10:00:00"))
        // At close: cash = 1,020,000, 存着 = 600,000, 先攒 = 300,000 → unspent = 120,000
        Savings.closeCycles(&ledger, now: nextMonth)
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        try ledger.validate()
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 900_000)

        let pending = try XCTUnwrap(Savings.pendingLeftover(in: ledger))
        XCTAssertEqual(pending.unspent, 120_000)

        let queue = HomeButler.queue(ledger, now: nextMonth)
        let topupIndex = try XCTUnwrap(queue.firstIndex { if case .savingsTopup = $0 { return true }; return false })
        let leftoverIndex = try XCTUnwrap(queue.firstIndex { if case .cycleLeftover = $0 { return true }; return false })
        XCTAssertLessThan(topupIndex, leftoverIndex, "先缺口/补回 (priority 1)、后余钱 (priority 2)")
        XCTAssertFalse(queue[leftoverIndex].isDismissible)

        // New cycle salary arrives Dec 1, then user spends heavily so available on Dec 20 is only 50,000 (< 120,000)
        var decSalary = Entry(date: nextMonth, amount: 1_000_000, nature: .income, accountID: bank.id, title: "12月工资")
        decSalary.planID = salary.id; decSalary.occurrence = d("2026-12-01")
        ledger.entries.append(decSalary)
        ledger.entries.append(Entry(date: d("2026-12-10 12:00:00"), amount: 770_000, accountID: bank.id, title: "大笔开销"))
        // Now Dec cash = 1,250,000, 存着 = 900,000, 先攒 = 300,000 → available = 50,000
        let dec18 = d("2026-12-18 12:00:00")
        let dec20 = d("2026-12-20 12:00:00")
        XCTAssertEqual(Finance.funds(ledger, now: dec20).available, 50_000)
        XCTAssertEqual(Savings.savableLeftover(for: pending, in: ledger, now: dec20), 50_000)

        // Full 120,000 is rejected when current available is only 50,000
        XCTAssertThrowsError(try Savings.resolveLeftover(cycleStart: pending.cycleStart, choice: .save, in: &ledger, now: dec20)) {
            XCTAssertEqual($0 as? YubaiError, .invalid("还能花的金额不够。"))
        }

        // Saving the currently available 50,000 posts at Dec 20 without rewriting Dec 18 historical balance
        try Savings.resolveLeftover(cycleStart: pending.cycleStart, choice: .save, amount: 50_000, in: &ledger, now: dec20)
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        try ledger.validate()
        XCTAssertNil(Savings.pendingLeftover(in: ledger))
        XCTAssertEqual(ledger.fixedSavingsTotal(now: dec18), 900_000, "确认入账按当下时间，不倒插改写历史余额")
        XCTAssertEqual(ledger.fixedSavingsTotal(now: dec20), 950_000)
        XCTAssertEqual(Finance.funds(ledger, now: dec20).available, 0)

        let transferID = try XCTUnwrap(ledger.savingHistory.last?.leftoverTransferID)
        let overview = Reserve.overview(ledger, now: dec20)
        XCTAssertFalse(overview.lines.contains { $0.id.hasPrefix("leftover:") }, "不再重复输出旧 leftover 行")
        let transferLine = try XCTUnwrap(overview.lines.first { $0.id == "transfer:" + transferID.uuidString })
        XCTAssertEqual(transferLine.title, "上期多剩")
        XCTAssertEqual(transferLine.amount, 50_000)

        // Undo leftover transfer cleanly restores 存着 and resets cycle leftover
        try Reserve.undoTransfer(transferID, in: &ledger, now: dec20)
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        try ledger.validate()
        XCTAssertEqual(ledger.fixedSavingsTotal(now: dec20), 900_000)
        XCTAssertEqual(ledger.savingHistory.last?.leftover, 0)
        XCTAssertNil(ledger.savingHistory.last?.leftoverTransferID)
        XCTAssertEqual(ledger.savingHistory.last?.leftoverChoice, .keep)
    }

    func testMultiCycleGapSettlesOlderPromptsAndOnlyAsksLatestClosedCycle() throws {
        // Case 1: Cycle 1 had unanswered leftover, Cycle 2 closes with shortfall → Cycle 1 auto-kept, only Cycle 2 shortfall asked
        var ledger = Ledger()
        let oct = d("2026-10-01 00:00:00")
        let bank = Account(name: "工资卡", kind: .bank, balance: 1_000_000, at: oct)
        ledger.accounts = [bank]
        ledger.cycleAnchor = .calendarMonth
        ledger.fixedSavings = 400_000
        ledger.savingRule = .fixed(300_000)
        Savings.closeCycles(&ledger, now: d("2026-11-01 12:00:00"))
        XCTAssertEqual(Savings.pendingLeftover(in: ledger)?.cycleStart, oct)

        // User ignores Nov leftover prompt and overspends in Nov so Dec 1 closes with shortfall
        ledger.entries.append(Entry(date: d("2026-11-15 12:00:00"), amount: 200_000, accountID: bank.id, title: "消费"))
        Savings.closeCycles(&ledger, now: nextMonth)
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        try ledger.validate()
        XCTAssertEqual(ledger.savingHistory[0].leftoverChoice, .keep)
        XCTAssertNil(Savings.pendingLeftover(in: ledger))
        XCTAssertEqual(Reserve.topupOffer(ledger, now: nextMonth)?.shortfallAmount, 200_000)

        // User also ignores Dec shortfall prompt; Cycle 3 (Dec) closes with surplus → Cycle 2 shortfall auto-forgiven, only Cycle 3 leftover asked
        ledger.entries.append(Entry(date: d("2026-12-05 12:00:00"), amount: 600_000, nature: .income, accountID: bank.id, title: "12月工资"))
        Savings.closeCycles(&ledger, now: thirdMonth)
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        try ledger.validate()
        XCTAssertNil(Reserve.topupOffer(ledger, now: thirdMonth), "旧期未答复缺口自动认亏，跨多期只问最近刚结束一期")
        XCTAssertEqual(Savings.pendingLeftover(in: ledger)?.cycleStart, d("2026-12-01"))
    }

    // MARK: 8. YHU-33 — 存着 timeline invariants (netting, legacy plan deposits, anchor decoupling, payback lifecycle)

    /// Payday cycles on the 10th; November salary received; 存着 6,000, saving 2,000 a month.
    private func paydayLedger(confirmsPayday: Bool = false) -> (Ledger, Account, Plan) {
        var ledger = Ledger()
        let bank = Account(name: "工资卡", kind: .bank, balance: 1_000_000, at: opening)
        ledger.accounts = [bank]
        ledger.cycleAnchor = .payday
        ledger.fixedSavings = 600_000
        ledger.savingRule = .fixed(200_000)
        var salary = Plan(title: "工资", amount: 800_000, dueDate: d("2026-10-10"), frequency: .monthly,
                          inflow: true, category: "工资", nature: .income)
        salary.accountID = bank.id
        ledger.plans = [salary]
        if confirmsPayday { ledger.paydayConfirmSince = d("2026-11-01") }
        ledger.entries = [salaryEntry(salary, bank: bank, occurrence: "2026-11-10", date: "2026-11-10 09:00:00")]
        return (ledger, bank, salary)
    }

    private func salaryEntry(_ plan: Plan, bank: Account, occurrence: String, date: String) -> Entry {
        var income = Entry(date: d(date), amount: plan.amount, nature: .income, accountID: bank.id, title: "工资", category: "工资")
        income.planID = plan.id; income.occurrence = d(occurrence); income.recordedAt = d(date)
        return income
    }

    /// The recorded rows (minus this cycle's set-aside) add up to 存着, and 存着 equals the formula's 存着 row.
    private func assertReserveInvariant(_ ledger: Ledger, at date: Date, file: StaticString = #filePath, line: UInt = #line) {
        let overview = Reserve.overview(ledger, now: date)
        let total = ledger.fixedSavingsTotal(now: date)
        XCTAssertEqual(overview.lines.reduce(0) { $0 + $1.amount } - overview.setAside, total, file: file, line: line)
        XCTAssertEqual(overview.total - overview.setAside, total, file: file, line: line)
        let row = Finance.spendableBreakdown(ledger, now: date).rows.first { $0.kind == .savings }
        XCTAssertEqual(-(row?.amount ?? 0), total, file: file, line: line)
    }

    /// 1. Put-backs in the withdrawal's cycle or later pay it back first-in first-out.
    func testPutBackNetsOutstandingWithdrawalsSoPaydayDoesNotAskAgain() throws {
        let payday = d("2026-12-10 12:00:00")
        var (ledger, bank, salary) = paydayLedger()
        ledger.entries.append(salaryEntry(salary, bank: bank, occurrence: "2026-12-10", date: "2026-12-10 09:00:00"))

        // 一取一存: net zero, nothing to make up.
        var roundTrip = ledger
        try Reserve.transfer(.take, amount: 100_000, in: &roundTrip, now: d("2026-11-20 10:00:00"))
        try Reserve.transfer(.putBack, amount: 100_000, in: &roundTrip, now: d("2026-11-20 10:05:00"))
        XCTAssertTrue(Reserve.withdrawals(roundTrip, now: payday).isEmpty)
        XCTAssertNil(Reserve.topupOffer(roundTrip, now: payday))

        // A later partial put-back reduces the payday question to what is still out.
        var partial = ledger
        try Reserve.transfer(.take, amount: 300_000, in: &partial, now: d("2026-11-20 10:00:00"))
        try Reserve.transfer(.putBack, amount: 100_000, in: &partial, now: d("2026-11-25 10:00:00"))
        let offer = try XCTUnwrap(Reserve.topupOffer(partial, now: payday))
        XCTAssertEqual(offer.withdrawalAmount, 200_000)

        // A put-back from an earlier cycle is savings, not a payback of a later withdrawal.
        var earlier = ledger
        try Reserve.transfer(.putBack, amount: 100_000, in: &earlier, now: d("2026-11-05 10:00:00"))
        try Reserve.transfer(.take, amount: 100_000, in: &earlier, now: d("2026-11-15 10:00:00"))
        XCTAssertEqual(Reserve.withdrawals(earlier, now: payday).first?.amount, 100_000)
    }

    /// 2. Legacy `.cyclePlan` put-backs in the cycle that was open at upgrade still offset that cycle's plan at close.
    func testLegacyCyclePlanPutBackInOpenCycleOffsetsPlanAcrossClose() throws {
        var (ledger, _, _, _, _) = baseLedger()
        ledger.savingsTransfers = [SavingsTransfer(id: UUID(), date: d("2026-11-10 10:00:00"), cycleStart: opening,
                                                   direction: .putBack, amount: 200_000, fromSetAside: 0, allocation: .cyclePlan)]
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger))
        Savings.closeCycles(&ledger, now: nextMonth)
        let record = try XCTUnwrap(ledger.savingHistory.last)
        XCTAssertEqual(record.depositsApplied, 200_000)
        XCTAssertEqual(record.saved, 500_000)
        XCTAssertNil(record.shortfall)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: nextMonth), 7_000_000, "6,500 + 200 legacy + 300 at close, not a second 500")
        assertReserveInvariant(ledger, at: nextMonth)
    }

    /// 3. Lowering 存着 below earmarked income takes effect exactly.
    func testLoweringSavingsBelowEarmarkedIncomeTakesEffect() throws {
        var (ledger, bankA, _, _, _) = baseLedger(saved: 0)
        var income = Entry(date: d("2026-11-05 10:00:00"), amount: 500_000, nature: .income, accountID: bankA.id,
                           title: "奖金", intoFixedSavings: true)
        income.recordedAt = d("2026-11-05 10:00:00")
        ledger.entries = [income]
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 500_000)
        for target: Int64 in [200_000, 0, 350_000] {
            Reserve.setTotal(target, in: &ledger, now: now)
            XCTAssertEqual(ledger.fixedSavingsTotal(now: now), target)
            try ledger.validate()
            assertReserveInvariant(ledger, at: now)
        }
        XCTAssertTrue(ledger.reserveAdjustments.allSatisfy { $0.appliedToSavings == true })
        // A later reconciliation leaves the chosen amount alone.
        try Reconciliation.apply(&ledger, actual: [bankA.id: Finance.balance(bankA, in: ledger, at: now)], now: now.addingTimeInterval(60))
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now.addingTimeInterval(60)), 350_000)
    }

    /// 4. Reconciling a balance never detaches 存着 postings: refunds still return in full and the close rolls back correctly.
    func testReconciliationDoesNotDetachSavingsTimeline() throws {
        var (ledger, bankA, _, _, _) = baseLedger(saved: 100_000)
        var income = Entry(date: d("2026-11-05 10:00:00"), amount: 300_000, nature: .income, accountID: bankA.id,
                           title: "奖金", intoFixedSavings: true)
        income.recordedAt = income.date
        var purchase = Entry(date: d("2026-11-10 10:00:00"), amount: 350_000, accountID: bankA.id, title: "相机", fromReserve: true)
        purchase.recordedAt = purchase.date
        ledger.entries = [income, purchase]
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 50_000)

        try Reconciliation.apply(&ledger, actual: [bankA.id: Finance.balance(bankA, in: ledger, at: now)], now: now)
        XCTAssertEqual(ledger.fixedSavings, 100_000, "Reconciliation no longer rewrites the 存着 base")
        XCTAssertEqual(ledger.accounts[0].openingDate, opening)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 50_000)
        XCTAssertNotNil(Reserve.overview(ledger, now: now).lines.first { $0.id == "income:" + income.id.uuidString })
        assertReserveInvariant(ledger, at: now)

        var refund = Entry(date: d("2026-11-21 10:00:00"), amount: 350_000, nature: .refund, accountID: bankA.id, title: "相机退款")
        refund.relatedEntryID = purchase.id; refund.recordedAt = refund.date
        ledger.entries.append(refund)
        XCTAssertEqual(ledger.fixedSavingsTotal(now: d("2026-11-22 00:00:00")), 400_000, "The full refund returns to 存着")

        // Payday: reconcile first, then close. The closing snapshot still sees the November income.
        var payday = ledger
        payday.entries.removeAll { $0.id == refund.id }
        try Reconciliation.apply(&payday, actual: [bankA.id: Finance.balance(bankA, in: payday, at: d("2026-12-01 08:00:00"))],
                                 now: d("2026-12-01 08:00:00"))
        let close = d("2026-12-01 00:00:00").addingTimeInterval(-0.001)
        XCTAssertEqual(WeeklyLetter.snapshot(payday, at: close).fixedSavingsTotal(now: close), 50_000)
        Savings.closeCycles(&payday, now: nextMonth)
        let record = try XCTUnwrap(payday.savingHistory.last)
        XCTAssertNil(record.reserveTruncated)
        XCTAssertEqual(record.saved, 500_000)
        XCTAssertEqual(payday.fixedSavingsTotal(now: nextMonth), 550_000)
        assertReserveInvariant(payday, at: nextMonth)
    }

    /// 5a. A put-back after accepting a make-up pays it off instead of being asked for twice.
    func testPutBackAndLeftoverOffsetAcceptedMakeUp() throws {
        let payday = d("2026-12-10 12:00:00")
        var (ledger, bank, salary) = paydayLedger()
        ledger.entries.append(salaryEntry(salary, bank: bank, occurrence: "2026-12-10", date: "2026-12-10 09:00:00"))
        try Reserve.transfer(.take, amount: 200_000, in: &ledger, now: d("2026-11-20 10:00:00"))
        let offer = try XCTUnwrap(Reserve.topupOffer(ledger, now: payday))
        try Reserve.resolveTopup(offer, choice: .makeUpNextCycle, in: &ledger, now: payday)
        XCTAssertEqual(Finance.funds(ledger, now: payday).savingRuleTarget, 400_000)

        var manual = ledger
        try Reserve.transfer(.putBack, amount: 150_000, in: &manual, now: d("2026-12-11 10:00:00"))
        XCTAssertEqual(Reserve.paybackProgress(manual, now: d("2026-12-11 12:00:00")).first?.remaining, 50_000)
        XCTAssertEqual(Finance.funds(manual, now: d("2026-12-11 12:00:00")).savingRuleTarget, 250_000)

        // 上期多剩 · 并进存着 is a put-back too.
        var leftover = ledger
        leftover.savingHistory = [CycleSaving(cycleStart: d("2026-11-10"), cycleEnd: d("2026-12-09"), income: 800_000,
                                              target: 200_000, saved: 0, unspent: 300_000)]
        try Savings.resolveLeftover(cycleStart: d("2026-11-10"), choice: .save, amount: 200_000, in: &leftover, now: d("2026-12-11 10:00:00"))
        XCTAssertEqual(Reserve.paybackProgress(leftover, now: d("2026-12-11 12:00:00")).first?.completed, true)
        XCTAssertEqual(Finance.funds(leftover, now: d("2026-12-11 12:00:00")).savingRuleTarget, 200_000)
    }

    /// 5b. A make-up that its cycle could not fund returns to the payday question; 5c. it can be given up.
    func testUnsavedMakeUpReturnsAsShortfallAndCanBeForgiven() throws {
        var ledger = Ledger()
        let bank = Account(name: "工资卡", kind: .bank, balance: 900_000, at: opening)
        ledger.accounts = [bank]; ledger.cycleAnchor = .calendarMonth
        ledger.fixedSavings = 600_000; ledger.savingRule = .fixed(300_000)
        ledger.entries.append(Entry(date: d("2026-11-15 12:00:00"), amount: 400_000, accountID: bank.id, title: "大额消费"))
        Savings.closeCycles(&ledger, now: nextMonth)
        let offer = try XCTUnwrap(Reserve.topupOffer(ledger, now: nextMonth))
        try Reserve.resolveTopup(offer, choice: .makeUpNextCycle, in: &ledger, now: nextMonth)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: nextMonth).paybackSaving, 400_000)

        var forgiven = ledger
        let ids = Set(Reserve.paybackProgress(forgiven, now: nextMonth).map(\.id))
        try Reserve.forgivePaybacks(ids, in: &forgiven, now: nextMonth)
        XCTAssertEqual(Finance.spendableBreakdown(forgiven, now: nextMonth).plannedSaving, 300_000)
        XCTAssertTrue(Reserve.paybackProgress(forgiven, now: nextMonth).isEmpty)
        XCTAssertThrowsError(try Reserve.forgivePaybacks(ids, in: &forgiven, now: nextMonth))
        forgiven = try LedgerCodec.decode(LedgerCodec.encode(forgiven)); try forgiven.validate()

        ledger.entries.append(Entry(date: d("2026-12-01 12:00:00"), amount: 1_000_000, nature: .income, accountID: bank.id, title: "12月工资"))
        ledger.entries.append(Entry(date: d("2026-12-15 12:00:00"), amount: 900_000, accountID: bank.id, title: "消费"))
        Savings.closeCycles(&ledger, now: thirdMonth)
        ledger = try LedgerCodec.decode(LedgerCodec.encode(ledger)); try ledger.validate()
        XCTAssertNotNil(ledger.reservePaybacks?.first?.closedAt)
        XCTAssertEqual(ledger.savingHistory.last?.shortfall, 200_000 + 400_000, "Unsaved make-up joins December's gap")
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: thirdMonth).plannedSaving, 300_000, "Not due forever")
        XCTAssertEqual(Reserve.topupOffer(ledger, now: thirdMonth)?.shortfallAmount, 600_000)
    }

    /// 6. Removing or lowering an earlier deposit cannot strand a later withdrawal or rewrite a settled close.
    func testRemovingEarlierDepositIsBlockedWhenLaterTimelineDependsOnIt() throws {
        var (ledger, bankA, _, _, _) = baseLedger(saved: 0)
        let putBack = try Reserve.transfer(.putBack, amount: 200_000, in: &ledger, now: d("2026-11-05 10:00:00"))
        let take = try Reserve.transfer(.take, amount: 150_000, in: &ledger, now: d("2026-11-10 10:00:00"))
        XCTAssertThrowsError(try Reserve.undoTransfer(putBack.id, in: &ledger, now: now)) {
            XCTAssertEqual($0 as? YubaiError, .invalid("后面的存取用到了这笔钱，请用「拿来花」调整。"))
        }
        try Reserve.undoTransfer(take.id, in: &ledger, now: now)
        try Reserve.undoTransfer(putBack.id, in: &ledger, now: now)

        var income = Entry(date: d("2026-11-05 10:00:00"), amount: 200_000, nature: .income, accountID: bankA.id,
                           title: "奖金", intoFixedSavings: true)
        income.recordedAt = income.date
        var purchase = Entry(date: d("2026-11-10 10:00:00"), amount: 150_000, accountID: bankA.id, title: "相机", fromReserve: true)
        purchase.recordedAt = purchase.date
        ledger.entries = [income, purchase]
        XCTAssertThrowsError(try EntryRecovery.delete(income.id, from: &ledger, now: now))
        var lowered = income; lowered.amount = 100_000
        XCTAssertThrowsError(try ManualBookkeeping.edit(lowered, in: &ledger, now: now))
        lowered.amount = 160_000
        XCTAssertNoThrow(try ManualBookkeeping.edit(lowered, in: &ledger, now: now))

        // A deposit before a close that already settled against 存着 stays.
        var settled = Ledger()
        let bank = Account(name: "工资卡", kind: .bank, balance: 900_000, at: opening)
        settled.accounts = [bank]; settled.cycleAnchor = .calendarMonth; settled.savingRule = .fixed(300_000)
        settled.fixedSavings = 0
        let deposit = try Reserve.transfer(.putBack, amount: 600_000, in: &settled, now: d("2026-11-02 10:00:00"))
        settled.entries.append(Entry(date: d("2026-11-15 12:00:00"), amount: 400_000, accountID: bank.id, title: "大额消费"))
        Savings.closeCycles(&settled, now: nextMonth)
        XCTAssertEqual(settled.savingHistory.last?.reserveTruncated, 100_000)
        XCTAssertThrowsError(try Reserve.undoTransfer(deposit.id, in: &settled, now: nextMonth))
    }

    /// 7. While the salary is late the payday card waits; once it arrives it asks from the new cycle's side.
    func testTopupCardWaitsWhileSalaryIsLate() throws {
        var (ledger, bank, salary) = paydayLedger(confirmsPayday: true)
        try Reserve.transfer(.take, amount: 100_000, in: &ledger, now: d("2026-11-20 10:00:00"))
        let late = d("2026-12-11 12:00:00")
        XCTAssertNotNil(Finance.cycleInfo(in: ledger, now: late).lateSince)
        XCTAssertNil(Reserve.topupOffer(ledger, now: late))
        ledger.entries.append(salaryEntry(salary, bank: bank, occurrence: "2026-12-10", date: "2026-12-11 09:00:00"))
        XCTAssertNil(Finance.cycleInfo(in: ledger, now: late).lateSince)
        XCTAssertEqual(Reserve.topupOffer(ledger, now: late)?.withdrawalAmount, 100_000)
    }

    /// 8. 存着 page rows: an opening row, the close boundary, and legacy goal reserves line up with the formula.
    func testReserveOverviewMatchesTotalAtCloseBoundaryAndWithLegacyGoals() throws {
        var (ledger, bankA, _, _, _) = baseLedger(saved: 300_000)
        ledger.goals = [Goal(title: "旧目标", target: 200_000, reserved: 100_000)]
        var income = Entry(date: d("2026-11-05 10:00:00"), amount: 50_000, nature: .income, accountID: bankA.id,
                           title: "红包", intoFixedSavings: true)
        income.recordedAt = income.date
        ledger.entries = [income]
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 450_000)
        XCTAssertEqual(Reserve.overview(ledger, now: now).lines.first { $0.id == "opening" }?.amount, 400_000)
        assertReserveInvariant(ledger, at: now)

        var record = CycleSaving(cycleStart: d("2026-11-01"), cycleEnd: d("2026-11-30"), income: 0, target: 500_000, saved: 500_000)
        record.orthogonalModel = true
        ledger.savingHistory = [record]
        let lastDay = d("2026-11-30 12:00:00")
        XCTAssertNil(Reserve.overview(ledger, now: lastDay).lines.first { $0.id.hasPrefix("monthly:") }, "Not merged before the close")
        assertReserveInvariant(ledger, at: lastDay)
        XCTAssertEqual(Reserve.overview(ledger, now: nextMonth).lines.first { $0.id.hasPrefix("monthly:") }?.amount, 500_000)
        assertReserveInvariant(ledger, at: nextMonth)
    }

    /// Review round 1, blocker 1: a settled withdrawal neither swallows later put-backs nor hands back ones it used.
    func testSettledWithdrawalsKeepTheirOwnPutBacksOnly() throws {
        let payday = d("2026-12-10 12:00:00")
        var (ledger, bank, salary) = paydayLedger()
        ledger.entries.append(salaryEntry(salary, bank: bank, occurrence: "2026-12-10", date: "2026-12-10 09:00:00"))
        let first = try Reserve.transfer(.take, amount: 200_000, in: &ledger, now: d("2026-11-20 10:00:00"))
        let offer = try XCTUnwrap(Reserve.topupOffer(ledger, now: payday))
        try Reserve.resolveTopup(offer, choice: .makeUpNextCycle, in: &ledger, now: payday)
        let janClose = d("2027-01-10 00:00:00").addingTimeInterval(-0.001)

        // A: the make-up was fully paid at January's close; a February 一取一存 nets to zero.
        var paidOff = ledger
        paidOff.reservePaybacks![0].payments = [ReservePaybackPayment(cycleStart: d("2026-12-10"), date: janClose, amount: 200_000)]
        try paidOff.validate()
        let second = try Reserve.transfer(.take, amount: 200_000, in: &paidOff, now: d("2027-01-15 10:00:00"))
        try Reserve.transfer(.putBack, amount: 200_000, in: &paidOff, now: d("2027-01-15 10:05:00"))
        let febWithdrawals = Reserve.withdrawals(paidOff, now: d("2027-02-10 12:00:00"))
        XCTAssertNil(febWithdrawals.first { $0.withdrawal == .transfer(second.id) })
        XCTAssertEqual(Reserve.paybackProgress(paidOff, now: d("2027-02-10 12:00:00")).first?.completed, true)

        // B: a put-back used against the first withdrawal before its make-up closed stays used.
        var expired = ledger
        try Reserve.transfer(.putBack, amount: 50_000, in: &expired, now: d("2026-12-20 10:00:00"))
        expired.reservePaybacks![0].closedAt = janClose
        let later = try Reserve.transfer(.take, amount: 100_000, in: &expired, now: d("2027-01-15 10:00:00"))
        let rows = Reserve.withdrawals(expired, now: d("2027-02-10 12:00:00"))
        XCTAssertEqual(rows.first { $0.withdrawal == .transfer(later.id) }?.amount, 100_000)
        XCTAssertEqual(rows.first { $0.withdrawal == .transfer(first.id) }?.amount, 150_000)
    }

    /// Review round 1, blocker 2: a purchase in a cycle that never entered history still nets a later put-back of its cycle.
    func testPurchaseOutsideHistoryNetsSameCyclePutBack() throws {
        var (ledger, bank, _) = paydayLedger()
        var purchase = Entry(date: d("2026-11-20 10:00:00"), amount: 100_000, accountID: bank.id, title: "相机", fromReserve: true)
        purchase.recordedAt = purchase.date
        ledger.entries.append(purchase)
        try Reserve.transfer(.putBack, amount: 100_000, in: &ledger, now: d("2026-11-25 10:00:00"))
        XCTAssertTrue(ledger.savingHistory.isEmpty)
        XCTAssertTrue(Reserve.withdrawals(ledger, now: d("2026-12-10 12:00:00")).isEmpty)
        XCTAssertTrue(Reserve.withdrawals(ledger, now: d("2027-01-10 12:00:00")).isEmpty)
    }

    /// Review round 1, blocker 3: deleting a deposit already spent by a later purchase is blocked even when 存着 looks unchanged.
    func testDeletingSpentDepositIsBlockedWhenTotalLooksUnchanged() throws {
        var (ledger, bankA, _, _, _) = baseLedger(saved: 0)
        func income(_ date: String, _ amount: Int64) -> Entry {
            var entry = Entry(date: d(date), amount: amount, nature: .income, accountID: bankA.id, title: "奖金", intoFixedSavings: true)
            entry.recordedAt = entry.date
            return entry
        }
        let first = income("2026-11-05 10:00:00", 200_000)
        var purchase = Entry(date: d("2026-11-10 10:00:00"), amount: 200_000, accountID: bankA.id, title: "相机", fromReserve: true)
        purchase.recordedAt = purchase.date
        ledger.entries = [first, purchase, income("2026-11-15 10:00:00", 300_000)]
        XCTAssertEqual(ledger.fixedSavingsTotal(now: now), 300_000)
        XCTAssertThrowsError(try EntryRecovery.delete(first.id, from: &ledger, now: now)) {
            XCTAssertEqual($0 as? YubaiError, .invalid("后面的存取用到了这笔钱，请用「拿来花」调整。"))
        }
        XCTAssertNoThrow(try EntryRecovery.delete(purchase.id, from: &ledger, now: now))
    }
}
