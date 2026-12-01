import XCTest
@testable import YubaiCore

final class PendingRecoveriesTests: XCTestCase {
    private let now = Dates.parse("2026-11-30 12:00")!

    private func fixture() -> (Ledger, Account) {
        let bank = Account(name: "银行卡", balance: 200_000, at: Dates.addDays(-60, to: now))
        var ledger = Ledger()
        ledger.accounts = [bank]
        ledger.cycleAnchor = .calendarMonth
        return (ledger, bank)
    }

    func testLendingAndPartialRecoveryChangeSpendableWithoutCountingAsSpending() throws {
        var (ledger, bank) = fixture()
        let spendableBefore = Finance.spendableBreakdown(ledger, now: now).rawR
        let lend = try LendingOperations.lend(50_000, from: bank.id, to: "小王", in: &ledger, now: now)
        let receivableID = try XCTUnwrap(lend.otherAccountID)
        XCTAssertEqual(lend.nature, .lend)
        XCTAssertEqual(lend.accountID, bank.id)
        XCTAssertEqual(Finance.balance(bank, in: ledger, at: now), 150_000)
        XCTAssertEqual(Finance.funds(ledger, now: now).spendable.rawR, spendableBefore - 50_000)
        let pending = PendingRecoveries(in: ledger, now: now)
        XCTAssertEqual(pending.total, 50_000)
        XCTAssertEqual(pending.items.map(\.source), [.loan(person: "小王")])

        let interval = DateInterval(start: Dates.day(now), end: Dates.addDays(1, to: Dates.day(now)))
        let spending = Finance.cashFlow(ledger, during: interval)
        XCTAssertEqual(spending.spending, 0)
        XCTAssertTrue(spending.spendingByCategory.isEmpty)
        let overview = OverviewAnalytics.review(in: ledger, selection: .current, now: now)
        XCTAssertEqual(overview.spent, 0)
        XCTAssertTrue(overview.slices.isEmpty)

        let recovered = try LendingOperations.recover(20_000, from: receivableID, into: bank.id, in: &ledger, now: now)
        XCTAssertEqual(recovered.map(\.nature), [.loanRecovery])
        XCTAssertEqual(recovered.map(\.accountID), [bank.id])
        XCTAssertEqual(recovered.map(\.otherAccountID), [receivableID])
        XCTAssertEqual(Finance.balance(bank, in: ledger, at: now), 170_000)
        XCTAssertEqual(Finance.spendableBreakdown(ledger, now: now).rawR, spendableBefore - 50_000 + 20_000)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).items.map(\.outstanding), [30_000])
        XCTAssertEqual(Finance.cashFlow(ledger, during: interval).income, 0)

        let beforeInvalidRecovery = ledger
        for amount in [0, 30_001] {
            XCTAssertThrowsError(try LendingOperations.recover(Int64(amount), from: receivableID, into: bank.id,
                                                              in: &ledger, now: now))
        }
        XCTAssertEqual(ledger, beforeInvalidRecovery)
        try LendingOperations.recover(1, from: receivableID, into: bank.id, in: &ledger, now: now)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).total, 29_999)
    }

    func testLendingReusesTrimmedCaseInsensitiveNamesAndCreatesNewOnes() throws {
        var (ledger, bank) = fixture()
        let first = try LendingOperations.lend(10_000, from: bank.id, to: "  Xiao Wang\n", in: &ledger, now: now)
        let earlier = Dates.addDays(-5, to: now)
        let second = try LendingOperations.lend(20_000, from: bank.id, to: "xIAO wang", in: &ledger, date: earlier, now: now)
        let third = try LendingOperations.lend(3_000, from: bank.id, to: "小李", in: &ledger, now: now)
        XCTAssertEqual(first.otherAccountID, second.otherAccountID)
        XCTAssertNotEqual(second.otherAccountID, third.otherAccountID)
        let receivables = ledger.accounts.filter { $0.kind == .receivable }
        XCTAssertEqual(receivables.map(\.name), ["Xiao Wang", "小李"])
        let pending = PendingRecoveries(in: ledger, now: now)
        XCTAssertEqual(pending.items.map(\.date), [earlier, now])
        XCTAssertEqual(pending.items.map(\.outstanding), [30_000, 3_000])

        let beforeInvalidLend = ledger
        XCTAssertThrowsError(try LendingOperations.lend(100, from: bank.id, to: " \n", in: &ledger, now: now))
        XCTAssertThrowsError(try LendingOperations.lend(0, from: bank.id, to: "小陈", in: &ledger, now: now))
        XCTAssertThrowsError(try LendingOperations.lend(100, from: receivables[0].id, to: "小陈", in: &ledger, now: now))
        XCTAssertEqual(ledger, beforeInvalidLend)
    }

    func testLegacyReceivablesAreHiddenAndGroupedWithoutMigration() throws {
        var (ledger, bank) = fixture()
        let legacy = Account(name: " Xiao Wang ", kind: .receivable, balance: 3_000, at: Dates.addDays(-40, to: now))
        var archived = Account(name: "xiao wang", kind: .receivable, balance: 2_000, at: Dates.addDays(-10, to: now))
        archived.archived = true
        let negative = Account(name: "待对账", kind: .receivable, balance: -600, at: Dates.addDays(-10, to: now))
        let empty = Account(name: "已结清", kind: .receivable, at: Dates.addDays(-10, to: now))
        ledger.accounts += [legacy, archived, negative, empty]

        XCTAssertEqual(ledger.visibleAccounts, [bank])
        XCTAssertEqual(OverviewAnalytics.assets(in: ledger, now: now).accounts.map(\.id), [bank.id])
        XCTAssertEqual(EntrySaveMapper.selectableAccounts(in: ledger, keeping: archived.id), [bank])
        let pending = PendingRecoveries(in: ledger, now: now)
        XCTAssertEqual(pending.items.map(\.id), [legacy.id])
        XCTAssertEqual(pending.items.map(\.source), [.loan(person: "Xiao Wang")])
        XCTAssertEqual(pending.items.map(\.daysOutstanding), [40])
        XCTAssertEqual(pending.total, 5_000)

        let recovered = try LendingOperations.recover(4_000, from: legacy.id, into: bank.id, in: &ledger, now: now)
        XCTAssertEqual(recovered.map(\.amount), [3_000, 1_000])
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).items.map(\.id), [legacy.id])
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).total, 1_000)
    }

    func testPostingAtAccountAnchorMovesBothBalances() throws {
        let bank = Account(name: "银行卡", balance: 20_000, at: now)
        let receivable = Account(name: "小王", kind: .receivable, balance: 2_000, at: now)
        var ledger = Ledger()
        ledger.accounts = [bank, receivable]

        try LendingOperations.lend(500, from: bank.id, to: receivable.name, in: &ledger, now: now)
        XCTAssertEqual(Finance.balance(bank, in: ledger, at: now), 19_500)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).total, 2_500)

        try LendingOperations.recover(1_000, from: receivable.id, into: bank.id, in: &ledger, now: now)
        XCTAssertEqual(Finance.balance(bank, in: ledger, at: now), 20_500)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).total, 1_500)
    }

    func testPendingRecoveriesCombineAndSettleLoanReimbursementAndSplit() throws {
        var (ledger, bank) = fixture()
        let lend = try LendingOperations.lend(50_000, from: bank.id, to: "小王", in: &ledger,
                                               date: Dates.addDays(-40, to: now), now: now)
        let receivableID = try XCTUnwrap(lend.otherAccountID)
        var reimbursement = Entry(date: Dates.addDays(-31, to: now), amount: 8_000, accountID: bank.id, title: "打车")
        reimbursement.pendingRecovery = .reimbursement
        var split = Entry(date: Dates.addDays(-30, to: now), amount: 12_000, accountID: bank.id, title: "聚餐")
        let people = ["小李", "小陈", "小林"].map { RecoveryParticipant(name: $0, amount: 3_000) }
        split.pendingRecovery = .split
        split.personalExpense = 3_000
        split.recoveryParticipants = people
        ledger.entries += [split, reimbursement]
        try EntryRecovery.receive(originalID: split.id, participantID: people[0].id, into: bank.id, in: &ledger, now: now)

        let pending = PendingRecoveries(in: ledger, now: now)
        XCTAssertEqual(pending.items.map(\.id), [receivableID, reimbursement.id, split.id])
        XCTAssertEqual(pending.items.map(\.daysOutstanding), [40, 31, 30])
        XCTAssertEqual(pending.items.map(\.outstanding), [50_000, 8_000, 6_000])
        XCTAssertEqual(pending.total, 64_000)
        guard case .bill(let entry, let status) = try XCTUnwrap(pending.items.last).source else {
            return XCTFail("Expected the split bill")
        }
        XCTAssertEqual(entry, split)
        XCTAssertEqual(status.kind, .split)
        XCTAssertEqual(status.people.filter { $0.receipt == nil }.map(\.participant), Array(people.dropFirst()))

        try EntryRecovery.receive(originalID: reimbursement.id, into: bank.id, in: &ledger, now: now)
        try LendingOperations.recover(50_000, from: receivableID, into: bank.id, in: &ledger, now: now)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).items.map(\.id), [split.id])
        for person in people.dropFirst() {
            try EntryRecovery.receive(originalID: split.id, participantID: person.id, into: bank.id, in: &ledger, now: now)
        }
        let settled = PendingRecoveries(in: ledger, now: now)
        XCTAssertTrue(settled.items.isEmpty)
        XCTAssertEqual(settled.total, 0)
    }

    func testLoanAgeMovesToNextUnpaidLendAndExcludesFutureOrDeletedPostings() throws {
        var (ledger, bank) = fixture()
        let first = try LendingOperations.lend(50_000, from: bank.id, to: "小王", in: &ledger,
                                                date: Dates.addDays(-40, to: now), now: now)
        try LendingOperations.lend(20_000, from: bank.id, to: "小王", in: &ledger,
                                   date: Dates.addDays(-10, to: now), now: now)
        try LendingOperations.lend(30_000, from: bank.id, to: "小王", in: &ledger,
                                   date: Dates.addDays(1, to: now), now: now)
        let deleted = try LendingOperations.lend(40_000, from: bank.id, to: "小王", in: &ledger,
                                                  date: Dates.addDays(-50, to: now), now: now)
        try EntryRecovery.delete(deleted.id, from: &ledger, now: now)
        let receivableID = try XCTUnwrap(first.otherAccountID)
        try LendingOperations.recover(49_999, from: receivableID, into: bank.id, in: &ledger, now: now)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).items.map(\.daysOutstanding), [40])
        try LendingOperations.recover(1, from: receivableID, into: bank.id, in: &ledger, now: now)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).items.map(\.daysOutstanding), [10])
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).total, 20_000)
    }

    func testBackdatedLendBeforeAnOldAccountsAnchorStillCounts() throws {
        var (ledger, bank) = fixture()
        let legacy = Account(name: "小李", kind: .receivable, at: Dates.addDays(-5, to: now))
        ledger.accounts.append(legacy)
        try LendingOperations.lend(30_000, from: bank.id, to: "小李", in: &ledger,
                                   date: Dates.addDays(-20, to: now), now: now)
        XCTAssertEqual(ledger.accounts.filter { $0.kind == .receivable }.count, 2)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).total, 30_000)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).items.map(\.daysOutstanding), [20])
    }

    func testOldOpeningBalanceKeepsItsAgeAfterANewLend() throws {
        var (ledger, bank) = fixture()
        let legacy = Account(name: "小陈", kind: .receivable, balance: 3_000, at: Dates.addDays(-40, to: now))
        ledger.accounts.append(legacy)
        try LendingOperations.lend(500, from: bank.id, to: "小陈", in: &ledger, now: now)
        XCTAssertEqual(PendingRecoveries(in: ledger, now: now).items.map(\.daysOutstanding), [40])
    }

    func testHiddenLendingAccountsRaiseNoReconcileCard() throws {
        var (ledger, bank) = fixture()
        try LendingOperations.lend(50_000, from: bank.id, to: "小王", in: &ledger, now: now)
        let stale = ButlerCards.detect(ledger, now: now).filter { $0.kind == .staleBalance }
        XCTAssertFalse(stale.contains { $0.facts.contains { $0.value == "小王" } })
        let receivable = try XCTUnwrap(ledger.accounts.first { $0.kind == .receivable })
        XCTAssertFalse(stale.contains { $0.dedupeKey.contains(receivable.id.uuidString) })
    }
}
