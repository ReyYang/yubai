import XCTest
@testable import YubaiCore

final class BillSelectionTests: XCTestCase {
    private let now = Dates.parse("2026-11-30 12:00")!

    private func fixture() -> (Ledger, Account) {
        let bank = Account(name: "银行卡", at: Dates.addDays(-1, to: now))
        var ledger = Ledger()
        ledger.accounts = [bank]
        return (ledger, bank)
    }

    func testBulkCategoryEditAppliesTogetherAndRollsBackOnFailure() throws {
        var (ledger, bank) = fixture()
        ledger.entries = ["餐饮", "购物", "住房"].map {
            Entry(date: now, amount: 100, accountID: bank.id, title: $0, category: $0)
        }
        let ids = Set(ledger.entries.map(\.id))
        XCTAssertEqual(LedgerOperations.categoryEditDirection(for: ids, in: ledger), .outflow)
        try LedgerOperations.bulkEdit(ids, category: "交通", nature: nil, in: &ledger)
        XCTAssertEqual(ledger.entries.map(\.category), ["交通", "交通", "交通"])
        XCTAssertEqual(ledger.entries.map(\.nature), [.expense, .expense, .expense])

        ledger.entries[2].deletedAt = now
        let beforeFailure = ledger
        XCTAssertThrowsError(try LedgerOperations.bulkEdit(ids, category: "购物", nature: nil, in: &ledger))
        XCTAssertEqual(ledger, beforeFailure)
    }

    func testPairedOrMixedSelectionsCannotChangeCategoryButTransferCanBeDeleted() throws {
        var (ledger, bank) = fixture()
        let cash = Account(name: "现金", kind: .cash, at: bank.anchorDate)
        ledger.accounts.append(cash)
        let expense = Entry(date: now, amount: 100, accountID: bank.id, title: "买菜")
        let income = Entry(date: now, amount: 500, nature: .income, accountID: bank.id, title: "奖金")
        var transfer = Entry(date: now, amount: 100, nature: .transfer, accountID: bank.id, title: "转账")
        transfer.otherAccountID = cash.id
        ledger.entries = [expense, income, transfer]
        XCTAssertNil(LedgerOperations.categoryEditDirection(for: [], in: ledger))
        XCTAssertNil(LedgerOperations.categoryEditDirection(for: [expense.id, income.id], in: ledger))
        XCTAssertNil(LedgerOperations.categoryEditDirection(for: [expense.id, UUID()], in: ledger))
        XCTAssertEqual(LedgerOperations.categoryEditDirection(for: [income.id], in: ledger), .inflow)
        for nature in Nature.allCases where nature.paired {
            var paired = transfer
            paired.nature = nature
            ledger.entries[2] = paired
            XCTAssertNil(LedgerOperations.categoryEditDirection(for: [expense.id, paired.id], in: ledger))
        }
        ledger.entries[2] = transfer
        let deleted = try EntryRecovery.delete([expense.id, transfer.id], from: &ledger, now: now)
        XCTAssertEqual(deleted, [expense.id, transfer.id])
        XCTAssertEqual(ledger.activeEntries, [income])
    }

    func testBatchDeleteIncludesLinkedReceiptAndOneUndoRestoresAll() throws {
        var (ledger, bank) = fixture()
        var split = Entry(date: now, amount: 500, accountID: bank.id, title: "聚餐")
        let person = RecoveryParticipant(name: "小王", amount: 200)
        split.pendingRecovery = .split
        split.personalExpense = 300
        split.recoveryParticipants = [person]
        let expense = Entry(date: now, amount: 100, accountID: bank.id, title: "买菜")
        let unrelated = Entry(date: now, amount: 100, accountID: bank.id, title: "早餐")
        ledger.entries = [split, expense, unrelated]
        let receipt = try EntryRecovery.receive(originalID: split.id, participantID: person.id, into: bank.id, in: &ledger, now: now)
        let before = ledger

        XCTAssertThrowsError(try EntryRecovery.delete([split.id, UUID()], from: &ledger, now: now))
        XCTAssertEqual(ledger, before)

        let deleted = try EntryRecovery.delete([split.id, expense.id], from: &ledger, now: now)
        XCTAssertEqual(deleted, [split.id, expense.id, receipt.id])
        XCTAssertEqual(ledger.activeEntries, [unrelated])
        try EntryRecovery.undoDelete(deleted, deletedAt: now, in: &ledger)
        XCTAssertEqual(ledger, before)

        let overlapping = try EntryRecovery.delete([split.id, expense.id, receipt.id], from: &ledger, now: now)
        XCTAssertEqual(overlapping, deleted)
        try EntryRecovery.undoDelete(overlapping, deletedAt: now, in: &ledger)
        XCTAssertEqual(ledger, before)
    }

    func testRefundsTakeExpenseCategoriesAndLinkedRefundsCannotChange() throws {
        var (ledger, bank) = fixture()
        let expense = Entry(date: now, amount: 100, accountID: bank.id, title: "买菜")
        let refund = Entry(date: now, amount: 30, nature: .refund, accountID: bank.id, title: "退款")
        var linked = Entry(date: now, amount: 20, nature: .refund, accountID: bank.id, title: "退一部分")
        linked.relatedEntryID = expense.id
        ledger.entries = [expense, refund, linked]
        XCTAssertEqual(LedgerOperations.categoryEditDirection(for: [refund.id], in: ledger), .outflow)
        XCTAssertEqual(LedgerOperations.categoryEditDirection(for: [expense.id, refund.id], in: ledger), .outflow)
        XCTAssertNil(LedgerOperations.categoryEditDirection(for: [expense.id, linked.id], in: ledger))
    }
}
