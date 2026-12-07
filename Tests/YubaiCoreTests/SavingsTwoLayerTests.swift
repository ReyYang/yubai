import XCTest
@testable import YubaiCore

/// YHU-7: 账户层只管钱在哪，归属层只管现金里锁住多少。
/// 还能花 = 现金 − 信用欠款 − 存着 − 本月剩余要存 − 本期未付固定账单。
final class SavingsTwoLayerTests: XCTestCase {
    private let opening = Dates.parse("2026-11-01")!
    private let now = Dates.parse("2026-11-20 12:00")!
    private let nextMonth = Dates.parse("2026-12-01 12:00")!

    /// 现金 80,000 / 存着 65,000 / 本月剩余要存 5,000 / 还能花 10,000.
    private func owner(cash: Int64 = 8_000_000, saved: Int64 = 6_500_000, plan: Int64? = 500_000) -> Ledger {
        var ledger = Ledger()
        ledger.accounts = [Account(name: "银行卡", balance: cash, at: opening)]
        ledger.cycleAnchor = .calendarMonth
        ledger.fixedSavings = saved
        ledger.savingRule = plan.map(SavingRule.fixed)
        return ledger
    }

    private func state(_ ledger: Ledger, at date: Date? = nil) -> (cash: Int64, saved: Int64, remaining: Int64, spendable: Int64) {
        let funds = Finance.funds(ledger, now: date ?? now)
        return (funds.cash, funds.fixedSavingsTotal, funds.spendable.remainingSaving, funds.spendable.rawR)
    }

    private func fund(_ ledger: inout Ledger, balance: Int64 = 2_000_000) -> UUID {
        let account = Account(name: "基金", kind: .investment, balance: balance, at: opening)
        ledger.accounts.append(account)
        return account.id
    }

    func testOwnerStartingPoint() {
        let value = state(owner())
        XCTAssertEqual(value.cash, 8_000_000)
        XCTAssertEqual(value.saved, 6_500_000)
        XCTAssertEqual(value.remaining, 500_000)
        XCTAssertEqual(value.spendable, 1_000_000)
    }

    // MARK: 规则 1 · 现金账户互转

    func testMovingCashBetweenCardsChangesNothing() {
        var ledger = owner()
        let term = Account(name: "定期存单", balance: 0, at: opening)
        let other = Account(name: "另一张卡", balance: 0, at: opening)
        ledger.accounts += [term, other]
        let before = state(ledger)
        var toCard = Entry(date: now, amount: 1_000_000, nature: .transfer, accountID: ledger.accounts[0].id, title: "换卡", category: "内部移动")
        toCard.otherAccountID = other.id
        var toTerm = Entry(date: now, amount: 3_000_000, nature: .transfer, accountID: ledger.accounts[0].id, title: "转定期", category: "内部移动")
        toTerm.otherAccountID = term.id
        ledger.entries += [toCard, toTerm]
        let after = state(ledger)
        XCTAssertEqual(after.cash, before.cash)
        XCTAssertEqual(after.saved, before.saved)
        XCTAssertEqual(after.remaining, before.remaining)
        XCTAssertEqual(after.spendable, before.spendable)
    }

    // MARK: 规则 2 · 存着变动

    func testDepositTowardPlanFillsRemainingAndKeepsSpendable() throws {
        var ledger = owner()
        XCTAssertTrue(Reserve.asksPlanChoice(ledger, now: now))
        let preview = Reserve.transferPreview(ledger, direction: .putBack, amount: 200_000, towardPlan: true, now: now)
        XCTAssertEqual(preview.availableAfter, 1_000_000)
        try Reserve.transfer(.putBack, amount: 200_000, towardPlan: true, in: &ledger, now: now)
        let value = state(ledger)
        XCTAssertEqual(value.saved, 6_700_000)
        XCTAssertEqual(value.remaining, 300_000)
        XCTAssertEqual(value.spendable, 1_000_000)
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertEqual(state(ledger, at: nextMonth).saved, 7_000_000)
        XCTAssertNil(Savings.pendingShortfall(in: ledger))
    }

    func testExtraDepositComesOutOfSpendable() throws {
        var ledger = owner()
        try Reserve.transfer(.putBack, amount: 200_000, towardPlan: false, in: &ledger, now: now)
        let value = state(ledger)
        XCTAssertEqual(value.saved, 6_700_000)
        XCTAssertEqual(value.remaining, 500_000)
        XCTAssertEqual(value.spendable, 800_000)
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertEqual(state(ledger, at: nextMonth).saved, 7_200_000)
    }

    func testDepositBeyondRemainingCountsTheRestAsExtra() throws {
        var ledger = owner()
        try Reserve.transfer(.putBack, amount: 700_000, towardPlan: true, in: &ledger, now: now)
        let value = state(ledger)
        XCTAssertEqual(value.saved, 7_200_000)
        XCTAssertEqual(value.remaining, 0)
        XCTAssertEqual(value.spendable, 800_000)
    }

    func testNothingLeftToSaveMeansExtraWithoutAsking() throws {
        var ledger = owner(plan: nil)
        XCTAssertFalse(Reserve.asksPlanChoice(ledger, now: now))
        let row = try Reserve.transfer(.putBack, amount: 200_000, towardPlan: true, in: &ledger, now: now)
        XCTAssertNil(row.towardPlan)
        XCTAssertEqual(state(ledger).spendable, 1_300_000)
    }

    func testWindfallIntoSavingsDoesNotFillThePlan() {
        var ledger = owner()
        ledger.entries.append(Entry(date: now, amount: 300_000, nature: .income, accountID: ledger.accounts[0].id,
                                    title: "奖金", intoFixedSavings: true))
        let value = state(ledger)
        XCTAssertEqual(value.cash, 8_300_000)
        XCTAssertEqual(value.saved, 6_800_000)
        XCTAssertEqual(value.remaining, 500_000)
        XCTAssertEqual(value.spendable, 1_000_000)
    }

    // MARK: 规则 3 · 现金 ↔ 投资

    private func buy(_ ledger: inout Ledger, fund: UUID, amount: Int64, side: SavingsSide?) {
        var entry = Entry(date: now, amount: amount, nature: .investBuy, accountID: ledger.accounts[0].id, title: "买基金", category: "内部移动")
        entry.otherAccountID = fund
        entry.savingsSide = side
        ledger.entries.append(entry)
    }

    func testBuyingFromSavingsLeavesSpendableAndPlanAlone() {
        var ledger = owner()
        let fundID = fund(&ledger)
        buy(&ledger, fund: fundID, amount: 500_000, side: .savings)
        let funds = Finance.funds(ledger, now: now)
        XCTAssertEqual(funds.cash, 7_500_000)
        XCTAssertEqual(funds.investments, 2_500_000)
        XCTAssertEqual(funds.fixedSavingsTotal, 6_000_000)
        XCTAssertEqual(funds.spendable.remainingSaving, 500_000)
        XCTAssertEqual(funds.spendable.rawR, 1_000_000)
        XCTAssertTrue(Reserve.overview(ledger, now: now).lines.contains { $0.id.hasPrefix("invest:") && $0.amount == -500_000 })
    }

    func testBuyingFromSpendableNeverFillsThePlan() {
        var ledger = owner()
        let fundID = fund(&ledger)
        buy(&ledger, fund: fundID, amount: 500_000, side: .spendable)
        let value = state(ledger)
        XCTAssertEqual(value.cash, 7_500_000)
        XCTAssertEqual(value.saved, 6_500_000)
        XCTAssertEqual(value.remaining, 500_000)
        XCTAssertEqual(value.spendable, 500_000)
    }

    func testRedeemingChoosesSavingsOrSpendable() {
        for (side, saved, spendable) in [(SavingsSide.savings, Int64(6_800_000), Int64(1_000_000)), (.spendable, 6_500_000, 1_300_000)] {
            var ledger = owner()
            let fundID = fund(&ledger)
            var sell = Entry(date: now, amount: 300_000, nature: .transfer, accountID: fundID, title: "赎回", category: "内部移动")
            sell.otherAccountID = ledger.accounts[0].id
            sell.savingsSide = side
            ledger.entries.append(sell)
            let value = state(ledger)
            XCTAssertEqual(value.cash, 8_300_000)
            XCTAssertEqual(value.saved, saved, "\(side)")
            XCTAssertEqual(value.remaining, 500_000)
            XCTAssertEqual(value.spendable, spendable, "\(side)")
        }
    }

    func testEntrySheetSavesTheChosenSide() throws {
        var ledger = owner()
        let fundID = fund(&ledger)
        var input = EntrySaveInput(type: .deposit, amountCents: 500_000, accountID: ledger.accounts[0].id,
                                   destinationAccountID: fundID, date: now)
        input.savingsSide = .savings
        try EntrySaveMapper.makeChange(input, in: ledger, now: now).apply(to: &ledger)
        XCTAssertEqual(ledger.entries.last?.nature, .investBuy)
        XCTAssertEqual(ledger.entries.last?.savingsSide, .savings)
        XCTAssertEqual(state(ledger).saved, 6_000_000)
        XCTAssertEqual(state(ledger).remaining, 500_000)
    }

    func testOlderInvestmentBillsKeepTheirReplay() {
        var ledger = owner()
        let fundID = fund(&ledger)
        buy(&ledger, fund: fundID, amount: 300_000, side: nil)
        let value = state(ledger)
        XCTAssertEqual(value.remaining, 200_000)
        XCTAssertEqual(value.spendable, 1_000_000)
    }

    // MARK: 规则 4 · 硬封条与做法 B

    /// 收入 15,000 / 要存 5,000 / 花费 12,000，余现金 3,000。
    private func overspent() -> Ledger {
        var ledger = owner(cash: 0, saved: 0)
        ledger.accounts[0] = Account(name: "银行卡", balance: 0, at: opening)
        let bank = ledger.accounts[0].id
        ledger.entries.append(Entry(date: Dates.parse("2026-11-10 09:00")!, amount: 1_500_000, nature: .income, accountID: bank, title: "工资"))
        ledger.entries.append(Entry(date: now, amount: 1_200_000, accountID: bank, title: "花销"))
        return ledger
    }

    func testOverspendingNeverShrinksThePlan() {
        let ledger = overspent()
        let funds = Finance.funds(ledger, now: now)
        XCTAssertEqual(funds.cash, 300_000)
        XCTAssertEqual(funds.spendable.remainingSaving, 500_000)
        XCTAssertEqual(funds.spendable.rawR, -200_000)
        XCTAssertEqual(funds.spendable.headlineTitle, "超支")
        XCTAssertEqual(funds.spendable.headlineAmount, 200_000)
    }

    func testCloseSealsWhatCashCoversAndAsksAboutTheGap() throws {
        var ledger = overspent()
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertEqual(state(ledger, at: nextMonth).saved, 300_000)
        let gap = try XCTUnwrap(Savings.pendingShortfall(in: ledger))
        XCTAssertEqual(gap.shortfall, 200_000)

        var carry = ledger
        try Savings.resolveShortfall(cycleStart: gap.cycleStart, choice: .carry, in: &carry, now: nextMonth)
        XCTAssertNil(Savings.pendingShortfall(in: carry))
        XCTAssertEqual(Finance.spendableBreakdown(carry, now: nextMonth).plannedSaving, 700_000)

        var forfeit = ledger
        try Savings.resolveShortfall(cycleStart: gap.cycleStart, choice: .forfeit, in: &forfeit, now: nextMonth)
        XCTAssertEqual(Finance.spendableBreakdown(forfeit, now: nextMonth).plannedSaving, 500_000)
        XCTAssertEqual(Finance.spendableBreakdown(carry, now: nextMonth).rawR,
                       Finance.spendableBreakdown(forfeit, now: nextMonth).rawR - 200_000)
        XCTAssertThrowsError(try Savings.resolveShortfall(cycleStart: gap.cycleStart, choice: .carry, in: &forfeit, now: nextMonth))

        // 补齐只挂一期：再下一期回到原计划。
        XCTAssertEqual(Finance.spendableBreakdown(carry, now: Dates.parse("2027-01-05 12:00")!).plannedSaving, 500_000)
    }

    func testMetPlanLeavesNoGapCard() {
        var ledger = owner()
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertNil(Savings.pendingShortfall(in: ledger))
        XCTAssertEqual(state(ledger, at: nextMonth).saved, 7_000_000)
    }

    // MARK: 零存款冷启动与设置

    func testColdStartCountsCreditDebt() {
        XCTAssertTrue(SettingsSummary.asksSavingStart(cash: 1_000_000, creditDebt: 600_000, monthlySaving: 500_000))
        XCTAssertFalse(SettingsSummary.asksSavingStart(cash: 1_000_000, creditDebt: 0, monthlySaving: 500_000))
        XCTAssertFalse(SettingsSummary.asksSavingStart(cash: 0, creditDebt: 0, monthlySaving: 0))
    }

    func testStartingNextPaydaySkipsOnlyThisCycle() {
        var ledger = owner(cash: 300_000, saved: 0)
        ledger.startSavingNextCycle(now: now)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: now).plannedSaving, 0)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: now).rawR, 300_000)
        Savings.closeCycles(&ledger, now: nextMonth)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: nextMonth).plannedSaving, 500_000)
        XCTAssertNil(Savings.pendingShortfall(in: ledger))
    }

    func testSavingSheetKeepsShareRule() {
        var ledger = owner(plan: nil)
        ledger.savingRule = .share(20)
        ledger.entries.append(Entry(date: Dates.parse("2026-11-10 09:00")!, amount: 1_000_000, nature: .income,
                                    accountID: ledger.accounts[0].id, title: "工资"))
        XCTAssertEqual(SettingsSummary.savingRule(amount: 200_000, in: ledger, now: now), .share(20))
        XCTAssertEqual(SettingsSummary.savingRule(amount: 300_000, in: ledger, now: now), .share(30))
        XCTAssertEqual(SettingsSummary.savingRule(amount: 0, in: ledger, now: now), .fixed(0))
        XCTAssertEqual(SettingsSummary.savingRule(amount: 300_000, in: owner(), now: now), .fixed(300_000))
    }

    // MARK: 兼容

    func testOldArchivesDecodeAndNewFieldsRoundTrip() throws {
        var ledger = owner()
        let fundID = fund(&ledger)
        buy(&ledger, fund: fundID, amount: 100_000, side: .savings)
        try Reserve.transfer(.putBack, amount: 100_000, towardPlan: true, in: &ledger, now: now)
        ledger.startSavingNextCycle(now: now)
        var record = CycleSaving(cycleStart: Dates.parse("2026-10-01")!, cycleEnd: Dates.parse("2026-10-31")!, income: 0, target: 500_000, saved: 300_000)
        record.shortfall = 200_000
        record.shortfallChoice = .carry
        record.shortfallCarriedInto = opening
        ledger.savingHistory = [record]
        let data = try JSONEncoder().encode(ledger)
        let decoded = try JSONDecoder().decode(Ledger.self, from: data)
        XCTAssertEqual(decoded.entries.last?.savingsSide, .savings)
        XCTAssertEqual(decoded.savingsTransfers.last?.towardPlan, true)
        XCTAssertEqual(decoded.savingSkippedCycleStart, ledger.savingSkippedCycleStart)
        XCTAssertEqual(decoded.savingHistory, ledger.savingHistory)

        let old = #"{"cycleStart":0,"cycleEnd":100,"income":0,"target":5,"saved":3}"#
        let cycle = try JSONDecoder().decode(CycleSaving.self, from: Data(old.utf8))
        XCTAssertNil(cycle.shortfall)
        let transfer = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","date":0,"cycleStart":0,"direction":"putBack","amount":5,"fromSetAside":0}"#
        XCTAssertFalse(try JSONDecoder().decode(SavingsTransfer.self, from: Data(transfer.utf8)).countsTowardPlan)
    }
}
