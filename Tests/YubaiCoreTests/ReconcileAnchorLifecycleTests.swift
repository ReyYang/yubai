import Foundation
import XCTest
@testable import YubaiCore

/// YHU-34: a balance check is an explicit event. A bill typed in again after a same-day check says whether that balance
/// already held it; an account changes kind, gets archived and comes back without breaking a bill or a plan; a 调整
/// keeps its direction through CSV and never shows up as spending.
final class ReconcileAnchorLifecycleTests: XCTestCase {
    private let start = Dates.parse("2026-12-01 00:00:00")!
    private func at(_ time: String) -> Date { Dates.parse("2026-12-10 " + time)! }

    private struct Fixture {
        var ledger: Ledger
        let bank: Account, wallet: Account, card: Account, fund: Account
    }

    private func fixture() -> Fixture {
        var ledger = Ledger()
        let bank = Account(name: "招行储蓄", kind: .bank, balance: 100_000, at: start)
        let wallet = Account(name: "支付宝", kind: .cash, balance: 20_000, at: start)
        let card = Account(name: "招行信用卡", kind: .credit, balance: -50_000, at: start)
        let fund = Account(name: "货币基金", kind: .investment, balance: 80_000, at: start)
        ledger.accounts = [bank, wallet, card, fund]
        return Fixture(ledger: ledger, bank: bank, wallet: wallet, card: card, fund: fund)
    }

    private func balance(_ account: Account, _ ledger: Ledger, _ now: Date) -> Int64 {
        Finance.balance(ledger.accounts.first { $0.id == account.id }!, in: ledger, at: now)
    }

    private func repayment(_ f: Fixture, amount: Int64 = 30_000, now: Date) throws -> ChangeSet {
        try ManualBookkeeping.change(amount: amount, nature: .repayment, accountID: f.bank.id, otherAccountID: f.card.id,
                                     day: now, purpose: "还信用卡", category: "内部移动", now: now)
    }

    // MARK: 1 · 同日对账后重记

    func testRetypingABillAfterASameDayCheckAsksAndCanKeepTheCheckedBalance() throws {
        var f = fixture()
        let first = try repayment(f, now: at("10:00:00"))
        try first.apply(to: &f.ledger)
        let checked = at("11:00:00")
        XCTAssertEqual(balance(f.bank, f.ledger, checked), 70_000)
        try Reconciliation.reconcileAccount(&f.ledger, accountID: f.bank.id, actualBalance: 70_000, now: checked)

        // Edited in place: the checked bank stays, the card (never checked) keeps the repayment.
        let inPlace = f.ledger
        XCTAssertEqual(balance(f.bank, inPlace, at("12:00:00")), 70_000)
        XCTAssertEqual(balance(f.card, inPlace, at("12:00:00")), -20_000)

        // Deleted and typed again: the same day's check may already hold it, so 记下 asks.
        guard case .addEntry(let original)? = first.items.first else { return XCTFail() }
        try EntryRecovery.delete(original.id, from: &f.ledger, now: at("11:30:00"))
        let retyped = try repayment(f, now: at("11:40:00"))
        let check = EntrySaveCheck.check(retyped, in: f.ledger, now: at("11:40:00"))
        XCTAssertEqual(check.reconciledAccounts.map(\.id), [f.bank.id])
        XCTAssertNil(check.overpaidCard)

        // 已算在余额里: the result matches editing in place.
        var held = f.ledger
        try retyped.apply(to: &held)
        EntrySaveCheck.markInReconciledBalance(retyped, accountIDs: check.reconciledAccounts.map(\.id), in: &held)
        try held.validate()
        XCTAssertEqual(balance(f.bank, held, at("12:00:00")), 70_000)
        XCTAssertEqual(balance(f.card, held, at("12:00:00")), -20_000)
        let stored = try LedgerCodec.decode(LedgerCodec.encode(held))
        XCTAssertEqual(balance(f.bank, stored, at("12:00:00")), 70_000)

        // 核对后新发生的: the bank moves again, as before.
        var fresh = f.ledger
        try retyped.apply(to: &fresh)
        XCTAssertEqual(balance(f.bank, fresh, at("12:00:00")), 40_000)

        // A later day is never held by that check.
        var tomorrow = held
        let index = tomorrow.entries.firstIndex { $0.inReconciledBalance != nil }!
        tomorrow.entries[index].date = Dates.parse("2026-12-11 09:00:00")!
        XCTAssertEqual(balance(f.bank, tomorrow, Dates.parse("2026-12-11 12:00:00")!), 40_000)
    }

    func testAnOrdinaryBillAfterACheckIsNotAskedAndAnOpeningDayIsNotACheck() throws {
        var f = fixture()
        try Reconciliation.reconcileAccount(&f.ledger, accountID: f.bank.id, actualBalance: 100_000, now: at("09:00:00"))
        let lunch = try ManualBookkeeping.change(amount: 3_000, nature: .expense, accountID: f.bank.id, day: at("12:00:00"),
                                                 purpose: "午饭", category: "餐饮", now: at("12:00:00"))
        XCTAssertTrue(EntrySaveCheck.check(lunch, in: f.ledger, now: at("12:00:00")).reconciledAccounts.isEmpty)

        // An account opened today has no check to ask about.
        var opened = Ledger()
        let today = Account(name: "新卡", kind: .bank, balance: 1_000, at: at("08:00:00"))
        let other = Account(name: "另一张", kind: .bank, balance: 1_000, at: at("08:00:00"))
        opened.accounts = [today, other]
        let move = try ManualBookkeeping.change(amount: 100, nature: .transfer, accountID: today.id, otherAccountID: other.id,
                                                day: at("09:00:00"), purpose: "转", category: "内部移动", now: at("09:00:00"))
        XCTAssertTrue(EntrySaveCheck.check(move, in: opened, now: at("09:00:00")).reconciledAccounts.isEmpty)
    }

    func testARepaymentThatLeavesTheCardInCreditIsCalledOut() throws {
        let f = fixture()
        let small = try repayment(f, amount: 50_000, now: at("10:00:00"))
        XCTAssertNil(EntrySaveCheck.check(small, in: f.ledger, now: at("10:00:00")).overpaidCard)
        let typo = try repayment(f, amount: 500_000, now: at("10:00:00"))
        let check = EntrySaveCheck.check(typo, in: f.ledger, now: at("10:00:00"))
        XCTAssertEqual(check.overpaidCard?.id, f.card.id)
        XCTAssertEqual(check.overpayment, 450_000)
    }

    func testARepaymentAlreadyInTheCheckedCardBalanceIsNotCalledAnOverpayment() throws {
        var f = fixture()
        let first = try repayment(f, amount: 50_000, now: at("10:00:00"))
        try first.apply(to: &f.ledger)
        XCTAssertEqual(balance(f.card, f.ledger, at("11:00:00")), 0)
        try Reconciliation.reconcileAccount(&f.ledger, accountID: f.card.id, actualBalance: 0, now: at("11:00:00"))
        guard case .addEntry(let original)? = first.items.first else { return XCTFail() }
        try EntryRecovery.delete(original.id, from: &f.ledger, now: at("11:30:00"))
        let retyped = try repayment(f, amount: 50_000, now: at("11:40:00"))

        // Asked first: whether the checked card balance already holds it decides whether the card moves at all.
        let found = EntrySaveCheck.check(retyped, in: f.ledger, now: at("11:40:00"))
        XCTAssertEqual(found.reconciledAccounts.map(\.id), [f.card.id])
        // 已算在余额里: the card stays at 0, so there is no overpayment to warn about.
        let held = EntrySaveCheck.check(retyped, in: f.ledger, now: at("11:40:00"), heldIn: [f.card.id])
        XCTAssertNil(held.overpaidCard)
        var kept = f.ledger
        try retyped.apply(to: &kept)
        EntrySaveCheck.markInReconciledBalance(retyped, accountIDs: [f.card.id], in: &kept)
        XCTAssertEqual(balance(f.card, kept, at("12:00:00")), 0)
        // 核对后新发生的: the card would go into credit, and that is still called out.
        XCTAssertEqual(found.overpaidCard?.id, f.card.id)
        XCTAssertEqual(found.overpayment, 50_000)
        // Holding only the other side does not hide the card's warning.
        XCTAssertEqual(EntrySaveCheck.check(retyped, in: f.ledger, now: at("11:40:00"), heldIn: [f.bank.id]).overpaidCard?.id, f.card.id)
    }

    func testPickingTheSameDayKeepsTheTimeAndMovingADayMovesBothSides() throws {
        let imported = at("09:31:07")
        XCTAssertEqual(Dates.keepingTime(of: imported, on: Dates.day(imported)), imported)
        XCTAssertEqual(Dates.keepingTime(of: imported, on: Dates.parse("2026-12-08")!), Dates.parse("2026-12-08 09:31:07")!)

        var f = fixture()
        var entry = Entry(date: imported, amount: 10_000, nature: .transfer, accountID: f.bank.id, title: "转账", category: "内部移动")
        entry.otherAccountID = f.wallet.id
        entry.otherDate = Dates.parse("2026-12-11 08:00:00")!
        entry.source = "导入"
        f.ledger.entries = [entry]
        var input = EntrySaveInput(type: .transfer, amountCents: 10_000, accountID: f.bank.id, destinationAccountID: f.wallet.id,
                                   date: Dates.keepingTime(of: imported, on: Dates.parse("2026-12-08")!))
        input.keepsRoute = true
        let moved = try EntrySaveMapper.editedEntry(entry.id, input: input, in: f.ledger, now: at("12:00:00"))
        XCTAssertEqual(moved.date, Dates.parse("2026-12-08 09:31:07")!)
        XCTAssertEqual(moved.otherDate, Dates.parse("2026-12-09 08:00:00")!)

        input.date = Dates.keepingTime(of: imported, on: Dates.day(imported))
        let same = try EntrySaveMapper.editedEntry(entry.id, input: input, in: f.ledger, now: at("12:00:00"))
        XCTAssertEqual(same.date, imported)
        XCTAssertEqual(same.otherDate, entry.otherDate)
    }

    // MARK: 2 · 改账户类型

    func testChangingAFundToCashRemapsItsBillsAndPlansInOneSave() throws {
        var f = fixture()
        var buy = Entry(date: at("09:00:00"), amount: 10_000, nature: .investBuy, accountID: f.bank.id, title: "申购", category: "内部移动", savingsSide: .spendable)
        buy.otherAccountID = f.fund.id
        var sell = Entry(date: at("10:00:00"), amount: 4_000, nature: .investSell, accountID: f.bank.id, title: "赎回", category: "内部移动", savingsSide: .savings)
        sell.otherAccountID = f.fund.id
        sell.otherDate = at("09:30:00")
        var gone = buy; gone.id = UUID(); gone.deletedAt = at("09:10:00")
        var plan = Plan(title: "定投", amount: 10_000, dueDate: start, frequency: .monthly, category: "内部移动", nature: .investBuy)
        plan.accountID = f.bank.id; plan.otherAccountID = f.fund.id
        buy.planID = plan.id; buy.occurrence = Dates.day(at("00:00:00"))
        f.ledger.entries = [buy, sell, gone]
        f.ledger.plans = [plan]
        try f.ledger.validate()
        let now = at("12:00:00")
        let before = (balance(f.bank, f.ledger, now), balance(f.fund, f.ledger, now))

        try Accounts.update(f.fund.id, .init(kind: .cash), in: &f.ledger, now: now)

        let byID = Dictionary(uniqueKeysWithValues: f.ledger.entries.map { ($0.id, $0) })
        XCTAssertEqual(byID[buy.id]?.nature, .transfer)
        XCTAssertNil(byID[buy.id]?.savingsSide)
        XCTAssertEqual(byID[gone.id]?.nature, .transfer)
        let movedSell = try XCTUnwrap(byID[sell.id])
        XCTAssertEqual(movedSell.nature, .transfer)
        XCTAssertEqual(movedSell.directionalRoute.from, f.fund.id)
        XCTAssertEqual(movedSell.directionalRoute.to, f.bank.id)
        XCTAssertEqual(movedSell.postingDate(for: f.fund.id), at("09:30:00"))
        XCTAssertEqual(movedSell.postingDate(for: f.bank.id), at("10:00:00"))
        XCTAssertEqual(f.ledger.plans[0].nature, .transfer)
        XCTAssertEqual(balance(f.bank, f.ledger, now), before.0)
        XCTAssertEqual(balance(f.fund, f.ledger, now), before.1)
    }

    func testABankCardThatIsReallyACardTurnsIntoCreditWithItsDebtNegative() throws {
        var f = fixture()
        let huabei = Account(name: "花呗", kind: .bank, balance: 30_000, at: start) // typed as what is owed
        f.ledger.accounts.append(huabei)
        var pay = Entry(date: at("09:00:00"), amount: 10_000, nature: .transfer, accountID: f.bank.id, title: "还花呗", category: "内部移动")
        pay.otherAccountID = huabei.id
        let spend = Entry(date: at("10:00:00"), amount: 2_000, nature: .expense, accountID: huabei.id, title: "奶茶", category: "餐饮")
        f.ledger.entries = [pay, spend]
        let now = at("12:00:00")

        try Accounts.update(huabei.id, .init(kind: .credit), in: &f.ledger, now: now)

        XCTAssertEqual(f.ledger.entries.first { $0.id == pay.id }?.nature, .repayment)
        XCTAssertEqual(balance(huabei, f.ledger, now), -30_000 + 10_000 - 2_000)
        XCTAssertEqual(balance(f.bank, f.ledger, now), 90_000)

        // And back again: the repayment is a 转账 and the figure reads as typed.
        try Accounts.update(huabei.id, .init(kind: .bank), in: &f.ledger, now: now)
        XCTAssertEqual(f.ledger.entries.first { $0.id == pay.id }?.nature, .transfer)
        XCTAssertEqual(f.ledger.accounts.first { $0.id == huabei.id }?.anchorBalance, 30_000)
    }

    // MARK: 3 · CSV 调整方向

    func testYubaiCSVKeepsTheDirectionOfAnAdjustment() throws {
        var f = fixture()
        let now = at("12:00:00")
        var down = Entry(date: at("09:00:00"), amount: 1_234, nature: .adjustmentOut, accountID: f.bank.id, title: "调整")
        down.source = "对余额"
        let up = Entry(date: at("10:00:00"), amount: 500, nature: .adjustmentIn, accountID: f.bank.id, title: "调整")
        f.ledger.entries = [down, up]
        let csv = LedgerBackup.entriesCSV(f.ledger)
        let table = try CSV.parse(CSV.decode(csv))
        XCTAssertEqual(table[1][2], "调减"); XCTAssertEqual(table[2][2], "调增")

        var fresh = Ledger(); fresh.accounts = f.ledger.accounts
        let preview = try BillImporter.preview(data: csv, filename: "yubai.csv", accountID: f.bank.id, ledger: fresh)
        XCTAssertEqual(preview.selectedEntries.map(\.nature), [.adjustmentOut, .adjustmentIn])
        _ = try BillImporter.commit(preview, data: csv, to: &fresh, now: now)
        XCTAssertEqual(balance(f.bank, fresh, now), balance(f.bank, f.ledger, now))
    }

    func testAnOlderExportsAdjustmentWithoutDirectionWaitsForThePerson() throws {
        let f = fixture()
        let header = "日期,金额,性质,用途,分类,小项,账户,转入账户,备注,来源"
        let text = "\u{FEFF}" + header + "\r\n2026-12-09 09:00,12.34,调整,调整,,,招行储蓄,,,对余额\r\n2026-12-09 10:00,-5.00,调整,调整,,,招行储蓄,,,对余额\r\n"
        var fresh = Ledger(); fresh.accounts = f.ledger.accounts
        let preview = try BillImporter.preview(data: Data(text.utf8), filename: "yubai.csv", accountID: f.bank.id, ledger: fresh)
        XCTAssertEqual(preview.rows.first { $0.line == 2 }?.status, .invalid)
        XCTAssertEqual(preview.selectedEntries.map(\.nature), [.adjustmentOut])
        XCTAssertEqual(preview.selectedEntries.first?.amount, 500)
    }

    // MARK: 4 · 归档

    func testArchivingAsksForAZeroBalanceKeepsOneCashAccountAndStopsItsFlows() throws {
        var f = fixture()
        let now = at("12:00:00")
        XCTAssertThrowsError(try Accounts.archive(f.wallet.id, in: &f.ledger, now: now))
        XCTAssertEqual(Accounts.archiveBlocks(f.wallet.id, in: f.ledger, now: now), [.balance(20_000)])

        var plan = Plan(title: "话费", amount: 5_000, dueDate: Dates.parse("2026-12-20")!, frequency: .monthly, category: "通讯")
        plan.accountID = f.wallet.id
        f.ledger.plans = [plan]
        XCTAssertEqual(Accounts.archiveBlocks(f.wallet.id, in: f.ledger, now: now), [.balance(20_000), .fixedFlows(["话费"])])

        try Accounts.archive(f.wallet.id, clearBalance: true, stopFixedFlows: true, in: &f.ledger, now: now)
        let wallet = try XCTUnwrap(f.ledger.accounts.first { $0.id == f.wallet.id })
        XCTAssertTrue(wallet.archived)
        XCTAssertEqual(Finance.balance(wallet, in: f.ledger, at: now), 0)
        XCTAssertFalse(f.ledger.plans[0].active && f.ledger.plans[0].endDate == nil)
        XCTAssertEqual(f.ledger.archivedAccounts.map(\.id), [f.wallet.id])

        // The bank is now the last cash account.
        try Reconciliation.reconcileAccount(&f.ledger, accountID: f.bank.id, actualBalance: 0, now: now)
        XCTAssertEqual(Accounts.archiveBlocks(f.bank.id, in: f.ledger, now: now), [.lastCashAccount])
        XCTAssertThrowsError(try Accounts.archive(f.bank.id, in: &f.ledger, now: now))

        try Accounts.unarchive(f.wallet.id, in: &f.ledger, now: now)
        XCTAssertTrue(f.ledger.archivedAccounts.isEmpty)
        XCTAssertEqual(Accounts.archiveBlocks(f.bank.id, in: f.ledger, now: now), [])
    }

    func testArchivedAccountsRaiseNoRemindersAndTakeNoNewPostings() throws {
        var f = fixture()
        let now = Dates.parse("2026-12-30 12:00:00")!
        var old = f.ledger.accounts[1]; old.archived = true; old.reconciled = false; f.ledger.accounts[1] = old
        f.ledger.entries = [
            Entry(date: Dates.parse("2026-12-02")!, amount: 100, nature: .expense, accountID: f.fund.id, title: "费", category: "其他支出"),
            Entry(date: Dates.parse("2026-12-02")!, amount: 100, nature: .expense, accountID: f.wallet.id, title: "旧", category: "其他支出"),
        ]
        let warnings = Finance.funds(f.ledger, now: now).warnings
        XCTAssertFalse(warnings.contains("有账户还没对过账。"))
        let stale = ButlerCards.detect(f.ledger, now: Dates.parse("2027-01-05 12:00:00")!).filter { $0.kind == .staleBalance }
        XCTAssertFalse(stale.contains { $0.action == .reconcileAccount(f.fund.id) })
        XCTAssertFalse(stale.contains { $0.action == .reconcileAccount(f.wallet.id) })

        var plan = Plan(title: "话费", amount: 5_000, dueDate: Dates.parse("2026-12-20")!, frequency: .monthly, category: "通讯")
        plan.accountID = f.wallet.id
        f.ledger.plans = [plan]
        XCTAssertThrowsError(try FixedFlows.settle(planID: plan.id, occurrence: plan.dueDate, in: f.ledger, now: now))
        // Naming the archived account outright is refused too, and so is naming it for a plan on an open account.
        XCTAssertThrowsError(try FixedFlows.settle(planID: plan.id, occurrence: plan.dueDate, accountID: f.wallet.id, in: f.ledger, now: now))
        var open = f.ledger
        open.plans[0].accountID = f.bank.id
        XCTAssertThrowsError(try FixedFlows.settle(planID: plan.id, occurrence: plan.dueDate, accountID: f.wallet.id, in: open, now: now))
        XCTAssertNoThrow(try FixedFlows.settle(planID: plan.id, occurrence: plan.dueDate, in: open, now: now))
        f.ledger.plans[0].autoPay = true
        let auto = FixedFlows.autoSettle(in: f.ledger, now: now)
        XCTAssertNil(auto)
    }

    // MARK: 5 · 核对余额

    func testAMatchingBalanceCanBeConfirmedAndACardCanHoldMoney() throws {
        var f = fixture()
        let now = Dates.parse("2026-12-30 12:00:00")!
        XCTAssertTrue(Finance.funds(f.ledger, now: now).warnings.contains { $0.contains("14 天") })
        for account in [f.bank, f.wallet, f.card] {
            let added = try Reconciliation.reconcileAccount(&f.ledger, accountID: account.id, actualBalance: balance(account, f.ledger, now), now: now)
            XCTAssertNil(added)
        }
        try Reconciliation.revalueInvestment(&f.ledger, accountID: f.fund.id, newValue: 80_000, now: now)
        XCTAssertFalse(Finance.funds(f.ledger, now: now).warnings.contains { $0.contains("14 天") })
        XCTAssertTrue(f.ledger.entries.isEmpty)

        let adjustment = try Reconciliation.reconcileAccount(&f.ledger, accountID: f.card.id, actualBalance: 12_000, now: now)
        XCTAssertEqual(adjustment?.nature, .adjustmentIn)
        XCTAssertEqual(balance(f.card, f.ledger, Dates.addDays(1, to: now)), 12_000)
    }

    // MARK: 6 · 调整不算收支

    func testAdjustmentsAndOwnMovesStayOutOfDailyNetsAndCannotBecomeSpending() throws {
        var f = fixture()
        let now = at("12:00:00")
        let lunch = Entry(date: at("11:00:00"), amount: 3_000, nature: .expense, accountID: f.bank.id, title: "午饭", category: "餐饮")
        var move = Entry(date: at("10:00:00"), amount: 50_000, nature: .transfer, accountID: f.bank.id, title: "转", category: "内部移动")
        move.otherAccountID = f.wallet.id
        f.ledger.entries = [lunch, move]
        let adjustment = try XCTUnwrap(Reconciliation.reconcileAccount(&f.ledger, accountID: f.card.id, actualBalance: -60_000, now: at("11:30:00")))

        XCTAssertEqual(HomeBillList.net(f.ledger.activeEntries), -3_000)
        XCTAssertEqual(TodayEntries(in: f.ledger, now: now).net, -3_000)
        XCTAssertEqual(QuickCaptureSnapshot(ledger: f.ledger, now: now).todayTotal, 3_000)

        var input = EntrySaveInput(type: .expense, amountCents: adjustment.amount, category: "其他支出", accountID: f.card.id,
                                   date: adjustment.date)
        input.recordedNature = nil
        XCTAssertThrowsError(try EntrySaveMapper.edit(adjustment.id, input: input, in: &f.ledger, now: now))
    }

    func testDeletingTheLatestAdjustmentPutsTheBookBalanceBackAndUndoAppliesItAgain() throws {
        var f = fixture()
        let checked = at("11:00:00"), now = at("12:00:00")
        let adjustment = try XCTUnwrap(Reconciliation.reconcileAccount(&f.ledger, accountID: f.bank.id, actualBalance: 95_000, now: checked))
        XCTAssertEqual(balance(f.bank, f.ledger, now), 95_000)
        let series = OverviewAnalytics.balanceSeries(for: f.ledger.accounts[0], in: f.ledger, now: now)

        let deletedAt = at("11:30:00")
        let deleted = try EntryRecovery.delete(adjustment.id, from: &f.ledger, now: deletedAt)
        XCTAssertEqual(balance(f.bank, f.ledger, now), 100_000)

        try EntryRecovery.undoDelete(deleted, deletedAt: deletedAt, in: &f.ledger)
        XCTAssertEqual(balance(f.bank, f.ledger, now), 95_000)
        XCTAssertEqual(OverviewAnalytics.balanceSeries(for: f.ledger.accounts[0], in: f.ledger, now: now), series)
    }
}
