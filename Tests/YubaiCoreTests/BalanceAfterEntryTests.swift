import XCTest
@testable import YubaiCore

/// 编辑账单 · 记完余额: the account balance right after a bill, in the home list's order.
final class BalanceAfterEntryTests: XCTestCase {
    private func at(_ text: String) -> Date { Dates.parse(text)! }
    private var card = Account(name: "招商储蓄卡", kind: .bank, balance: 330_000, at: Dates.parse("2026-11-01 00:00:00")!)
    private var credit = Account(name: "招商信用卡", kind: .credit, balance: -124_525, at: Dates.parse("2026-11-01 00:00:00")!)
    private var fund = Account(name: "余额宝", kind: .cash, balance: 1_200_000, at: Dates.parse("2026-11-01 00:00:00")!)

    private func bill(_ amount: Int64, _ date: String, recorded: String? = nil, nature: Nature = .expense, account: Account? = nil) -> Entry {
        var entry = Entry(date: at(date), amount: amount, nature: nature, accountID: (account ?? card).id, title: "账", category: "餐饮")
        entry.recordedAt = recorded.map(at)
        return entry
    }
    private func ledger(_ entries: [Entry]) -> Ledger {
        var ledger = Ledger()
        ledger.accounts = [card, credit, fund]
        ledger.entries = entries
        return ledger
    }
    private func balances(_ entry: Entry, _ ledger: Ledger) -> [Int64] { BalanceAfterEntry.lines(for: entry, in: ledger).map(\.balance) }

    func testEachBillFollowsTheOneBeforeItAndTheLastIsTheBalanceNow() {
        let first = bill(2_525, "2026-11-30 09:00:00", recorded: "2026-11-30 09:00:00")
        let second = bill(3_475, "2026-11-30 00:00:00", recorded: "2026-11-30 18:40:00")
        let book = ledger([second, first])
        XCTAssertEqual(balances(first, book), [327_475])
        XCTAssertEqual(balances(second, book), [324_000])
        XCTAssertEqual(balances(second, book), [Finance.balance(card, in: book, at: at("2026-11-30 23:00:00"))])
    }

    func testIncomeAddsToTheBalance() {
        let spend = bill(6_000, "2026-11-29 12:00:00")
        let pay = bill(800_000, "2026-11-30 10:00:00", nature: .income)
        XCTAssertEqual(balances(pay, ledger([spend, pay])), [1_124_000])
    }

    func testBillBackfilledTodayForYesterdaySitsInYesterday() {
        let today = bill(1_000, "2026-11-30 08:00:00", recorded: "2026-11-30 08:00:00")
        let backfill = bill(500, "2026-11-29 00:00:00", recorded: "2026-11-30 19:00:00")
        let book = ledger([today, backfill])
        XCTAssertEqual(balances(backfill, book), [329_500])
        XCTAssertEqual(balances(today, book), [328_500])
    }

    func testTransferGivesBothSides() {
        var move = bill(100_000, "2026-11-30 10:00:00", nature: .transfer)
        move.otherAccountID = fund.id
        let lines = BalanceAfterEntry.lines(for: move, in: ledger([move]))
        XCTAssertEqual(lines.map(\.accountName), ["招商储蓄卡", "余额宝"])
        XCTAssertEqual(lines.map(\.balance), [230_000, 1_300_000])
    }

    func testCreditCardOwes() {
        let swipe = bill(3_475, "2026-11-30 10:00:00", account: credit)
        let line = BalanceAfterEntry.lines(for: swipe, in: ledger([swipe])).first!
        XCTAssertTrue(line.owes)
        XCTAssertEqual(line.balance, -128_000)
    }

    func testUnsavedDraftReplacesTheSavedBill() {
        let saved = bill(3_475, "2026-11-30 10:00:00")
        let later = bill(1_000, "2026-11-30 11:00:00")
        var draft = saved
        draft.amount = 5_000
        XCTAssertEqual(balances(draft, ledger([saved, later])), [325_000])
    }

    func testNoLineBeforeTheAccountWasOpenedOrForAnArchivedAccount() {
        let old = bill(1_000, "2026-10-20 10:00:00")
        XCTAssertEqual(balances(old, ledger([old])), [])
        var book = ledger([bill(1_000, "2026-11-30 10:00:00")])
        book.accounts[0].archived = true
        XCTAssertEqual(balances(book.entries[0], book), [])
    }

    func testDeletedBillsDoNotCount() {
        var gone = bill(9_900, "2026-11-30 09:00:00")
        gone.deletedAt = at("2026-11-30 09:30:00")
        let kept = bill(1_000, "2026-11-30 10:00:00")
        XCTAssertEqual(balances(kept, ledger([gone, kept])), [329_000])
    }

    func testABillNotPostedYetIsLeftOutLikeTheBalanceNow() {
        // Recorded yesterday by an import merge, but it only posts at 18:00 today.
        let later = bill(20_000, "2026-11-30 18:00:00", recorded: "2026-11-29 20:00:00")
        let seen = bill(5_000, "2026-11-30 09:00:00", recorded: "2026-11-30 09:00:00")
        let book = ledger([later, seen])
        let now = at("2026-11-30 10:00:00")
        XCTAssertEqual(BalanceAfterEntry.lines(for: seen, in: book, now: now).map(\.balance), [325_000])
        XCTAssertEqual(325_000, Finance.balance(card, in: book, at: now))
    }

    func testTransferFarSidePostingLaterCountsOnItsOwnDay() {
        var move = bill(10_000, "2026-11-29 10:00:00", nature: .transfer)
        move.otherAccountID = fund.id; move.otherDate = at("2026-11-30 10:00:00")
        let spend = bill(1_000, "2026-11-29 20:00:00", account: fund)
        let book = ledger([move, spend])
        XCTAssertEqual(BalanceAfterEntry.lines(for: spend, in: book, now: at("2026-11-30 12:00:00")).map(\.balance), [1_199_000])
        XCTAssertEqual(BalanceAfterEntry.lines(for: move, in: book, now: at("2026-11-30 12:00:00")).map(\.balance), [320_000, 1_209_000])
    }
}
