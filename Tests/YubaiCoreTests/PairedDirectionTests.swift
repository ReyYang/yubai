import Foundation
import XCTest
@testable import YubaiCore

/// YHU-35: paired bills read back 从 → 到 as the money went, 待 AA leaves no stale share behind,
/// a share may come back in parts, and a 支出 that pays back a card can be a 信用还款.
final class PairedDirectionTests: XCTestCase {
    private let now = Dates.parse("2026-12-10 12:00:00")!
    private let start = Dates.parse("2026-12-01 00:00:00")!

    private struct Fixture {
        var ledger: Ledger
        let bank: Account, wallet: Account, credit: Account, fund: Account
    }

    private func fixture() -> Fixture {
        var ledger = Ledger()
        let bank = Account(name: "招行储蓄", kind: .bank, balance: 1_000_000, at: start)
        let wallet = Account(name: "支付宝", kind: .cash, balance: 200_000, at: start)
        let credit = Account(name: "招行信用卡", kind: .credit, balance: -300_000, at: start)
        let fund = Account(name: "基金账户", kind: .investment, balance: 500_000, at: start)
        ledger.accounts = [bank, wallet, credit, fund]
        return Fixture(ledger: ledger, bank: bank, wallet: wallet, credit: credit, fund: fund)
    }

    private func pair(_ nature: Nature, _ accountID: UUID, _ other: UUID?, title: String = "x", on day: Date? = nil) -> Entry {
        var entry = Entry(date: day ?? now, amount: 100, nature: nature, accountID: accountID, title: title, category: "内部移动")
        entry.otherAccountID = other
        return entry
    }

    private func added(_ change: ChangeSet) -> EntryDraft? {
        guard case .addEntry(let draft)? = change.items.first else { return nil }
        return draft
    }

    // MARK: 1 · 从 → 到

    func testDirectionalRouteReadsInflowPairsFromTheirSource() {
        let cash = UUID(), other = UUID()
        for nature in [Nature.investSell, .borrow, .loanRecovery] {
            let entry = pair(nature, cash, other)
            XCTAssertEqual(entry.directionalRoute.from, other, "\(nature)")
            XCTAssertEqual(entry.directionalRoute.to, cash, "\(nature)")
        }
        for nature in [Nature.investBuy, .repayment, .lend, .loanReturn, .transfer] {
            let entry = pair(nature, cash, other)
            XCTAssertEqual(entry.directionalRoute.from, cash, "\(nature)")
            XCTAssertEqual(entry.directionalRoute.to, other, "\(nature)")
        }
        // A one-sided import has no source to show; it keeps its only account.
        let lone = pair(.investSell, cash, nil)
        XCTAssertEqual(lone.directionalRoute.from, cash)
        XCTAssertNil(lone.directionalRoute.to)
    }

    func testEditedRedemptionWithAnotherCashAccountStaysARedemption() throws {
        var f = fixture()
        let sell = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 100_000, purpose: "基金赎回", accountID: f.fund.id,
                           destinationAccountID: f.bank.id, date: now), in: f.ledger, now: now)
        XCTAssertEqual(added(sell)?.nature, .investSell)
        XCTAssertEqual(added(sell)?.accountID, f.bank.id)
        XCTAssertEqual(added(sell)?.otherAccountID, f.fund.id)
        try sell.apply(to: &f.ledger)
        let id = try XCTUnwrap(added(sell)?.id)
        let saved = try XCTUnwrap(f.ledger.entries.first { $0.id == id })
        XCTAssertEqual(saved.directionalRoute.from, f.fund.id)

        // The sheet shows 从 基金 → 到 招行; the person moves 到 to 支付宝 and the bill decides afresh.
        try EntrySaveMapper.edit(id, input: EntrySaveInput(type: .transfer, amountCents: 100_000, purpose: "基金赎回",
                                                           accountID: f.fund.id, destinationAccountID: f.wallet.id, date: now),
                                 in: &f.ledger, now: now)
        let edited = try XCTUnwrap(f.ledger.entries.first { $0.id == id })
        XCTAssertEqual(edited.nature, .investSell)
        XCTAssertEqual(edited.accountID, f.wallet.id)
        XCTAssertEqual(edited.otherAccountID, f.fund.id)
        let funds = Finance.funds(f.ledger, now: now)
        XCTAssertEqual(funds.investments, 400_000, "赎回 never turns into 申购")
        XCTAssertEqual(funds.cash, 1_300_000)
    }

    func testCopiedInflowPairInFlowOrderIsStoredOnItsCashAccount() throws {
        let f = fixture()
        // 再记一笔 of a 借入 hands 从 信用 → 到 招行 with the recorded nature.
        let borrow = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 50_000, accountID: f.credit.id, destinationAccountID: f.bank.id,
                           date: now, recordedNature: .borrow), in: f.ledger, now: now)
        XCTAssertEqual(added(borrow)?.accountID, f.bank.id)
        XCTAssertEqual(added(borrow)?.otherAccountID, f.credit.id)
        var ledger = f.ledger
        XCTAssertNoThrow(try borrow.apply(to: &ledger))
        // Storage order is still accepted as it was.
        let stored = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 50_000, accountID: f.bank.id, destinationAccountID: f.fund.id,
                           date: now, recordedNature: .investSell), in: f.ledger, now: now)
        XCTAssertEqual(added(stored)?.accountID, f.bank.id)
        XCTAssertEqual(added(stored)?.otherAccountID, f.fund.id)
    }

    func testFrequentSuggestionFromRedemptionsReplaysAsRedemption() throws {
        var f = fixture()
        for day in [Dates.parse("2026-12-03 10:00:00")!, Dates.parse("2026-12-06 10:00:00")!] {
            var entry = pair(.investSell, f.bank.id, f.fund.id, title: "基金赎回", on: day)
            entry.amount = 20_000
            entry.recordedAt = day
            entry.purpose = "基金赎回"
            entry.savingsSide = .spendable
            f.ledger.entries.append(entry)
        }
        let suggestion = try XCTUnwrap(EntryHistory.suggestedRepeats(in: f.ledger, now: now).first { $0.purpose == "基金赎回" })
        XCTAssertEqual(suggestion.accountID, f.fund.id)
        XCTAssertEqual(suggestion.otherAccountID, f.bank.id)
        let change = try EntryHistory.repeatChange(suggestion, in: f.ledger, now: now)
        XCTAssertEqual(added(change)?.nature, .investSell)
        XCTAssertEqual(added(change)?.accountID, f.bank.id)
        XCTAssertEqual(added(change)?.otherAccountID, f.fund.id)
    }

    func testEditedLendWithAnotherCashAccountKeepsTheBorrower() throws {
        var f = fixture()
        let lent = try LendingOperations.lend(30_000, from: f.bank.id, to: "小王", in: &f.ledger, date: now, now: now)
        let borrower = try XCTUnwrap(lent.otherAccountID)
        try EntrySaveMapper.edit(lent.id, input: EntrySaveInput(type: .transfer, amountCents: 30_000, purpose: "小王",
                                                                accountID: f.wallet.id, destinationAccountID: borrower, date: now),
                                 in: &f.ledger, now: now)
        let edited = try XCTUnwrap(f.ledger.entries.first { $0.id == lent.id })
        XCTAssertEqual(edited.nature, .lend)
        XCTAssertEqual(edited.accountID, f.wallet.id)
        XCTAssertEqual(edited.otherAccountID, borrower)
    }

    // MARK: 2 · 待 AA cleared

    private func splitBill(_ f: inout Fixture, amount: Int64 = 10_000, share: Int64? = 3_000) throws -> UUID {
        let change = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .expense, amountCents: amount, purpose: "聚餐", category: "餐饮", accountID: f.bank.id,
                           date: now, exception: .split, personalExpenseCents: share), in: f.ledger, now: now)
        try change.apply(to: &f.ledger)
        return try XCTUnwrap(added(change)?.id)
    }

    func testCancellingSplitWithSameAmountDropsPersonalShare() throws {
        var f = fixture()
        let id = try splitBill(&f)
        try EntrySaveMapper.edit(id, input: EntrySaveInput(type: .expense, amountCents: 10_000, purpose: "聚餐", category: "餐饮",
                                                           accountID: f.bank.id, date: now),
                                 in: &f.ledger, now: now)
        let edited = try XCTUnwrap(f.ledger.entries.first { $0.id == id })
        XCTAssertNil(edited.pendingRecovery)
        XCTAssertNil(edited.personalExpense, "the whole 100 is spending again")
        XCTAssertNil(edited.recoveryParticipants)
    }

    func testSplitTurnedReimbursementDropsPersonalShare() throws {
        var f = fixture()
        let id = try splitBill(&f)
        try EntrySaveMapper.edit(id, input: EntrySaveInput(type: .expense, amountCents: 10_000, purpose: "聚餐", category: "餐饮",
                                                           accountID: f.bank.id, date: now, exception: .reimbursement),
                                 in: &f.ledger, now: now)
        let edited = try XCTUnwrap(f.ledger.entries.first { $0.id == id })
        XCTAssertEqual(edited.pendingRecovery, .reimbursement)
        XCTAssertNil(edited.personalExpense)
        try EntryRecovery.receive(originalID: id, into: f.bank.id, in: &f.ledger, now: now)
        XCTAssertEqual(EntryRecovery.status(for: edited, in: f.ledger, now: now)?.remaining, 0)
        XCTAssertGreaterThanOrEqual(Finance.spendingAmount(edited, ledger: f.ledger), 0)
    }

    func testCancellingSplitOnARentBillKeepsTheRentShare() throws {
        var f = fixture()
        let id = try splitBill(&f)
        let rent = Rent(monthlyTotal: 10_000, personalShare: 4_000, startDate: start, nextDueDate: now, monthsPerPayment: 1)
        f.ledger.rents = [rent]
        let index = try XCTUnwrap(f.ledger.entries.firstIndex { $0.id == id })
        f.ledger.entries[index].rentID = rent.id
        f.ledger.entries[index].rentPeriod = start
        try f.ledger.validate()
        try EntrySaveMapper.edit(id, input: EntrySaveInput(type: .expense, amountCents: 10_000, purpose: "聚餐", category: "餐饮",
                                                           accountID: f.bank.id, date: now),
                                 in: &f.ledger, now: now)
        let edited = try XCTUnwrap(f.ledger.entries.first { $0.id == id })
        XCTAssertNil(edited.pendingRecovery)
        XCTAssertEqual(edited.personalExpense, 4_000, "the rent's own share, not the old 待 AA share")
    }

    // MARK: 3 · parts and 0

    func testRaisingTheBillAfterAPartPaidKeepsWhatCameBack() throws {
        var f = fixture()
        let id = try splitBill(&f)
        let person = try XCTUnwrap(f.ledger.entries.first { $0.id == id }?.recoveryParticipants?.first)
        var part = Entry(date: now, amount: 2_000, nature: .refund, accountID: f.bank.id, title: "聚餐", category: "餐饮")
        part.relatedEntryID = id
        part.recoveryParticipantID = person.id
        f.ledger.entries.append(part)
        try EntrySaveMapper.edit(id, input: EntrySaveInput(type: .expense, amountCents: 12_000, purpose: "聚餐", category: "餐饮",
                                                           accountID: f.bank.id, date: now, exception: .split, personalExpenseCents: 3_000),
                                 in: &f.ledger, now: now)
        let edited = try XCTUnwrap(f.ledger.entries.first { $0.id == id })
        XCTAssertEqual(edited.recoveryParticipants?.map(\.amount), [9_000], "2 already back + the 7 still owed")
        let status = try XCTUnwrap(EntryRecovery.status(for: edited, in: f.ledger, now: now))
        XCTAssertEqual(status.remaining, 7_000)
        XCTAssertEqual(status.people.first?.outstanding, 7_000)
    }

    func testParticipantMayPayBackInParts() throws {
        var f = fixture()
        let id = try splitBill(&f)
        let bill = try XCTUnwrap(f.ledger.entries.first { $0.id == id })
        let person = try XCTUnwrap(bill.recoveryParticipants?.first)
        XCTAssertEqual(person.amount, 7_000)

        var part = Entry(date: now, amount: 2_000, nature: .refund, accountID: f.bank.id, title: "聚餐", category: "餐饮")
        part.relatedEntryID = id
        part.recoveryParticipantID = person.id
        part.recoveryIntoReserve = false
        f.ledger.entries.append(part)
        XCTAssertNoThrow(try f.ledger.validate())

        let status = try XCTUnwrap(EntryRecovery.status(for: bill, in: f.ledger, now: now))
        let first = try XCTUnwrap(status.people.first)
        XCTAssertTrue(first.isPending)
        XCTAssertEqual(first.received, 2_000)
        XCTAssertEqual(first.outstanding, 5_000)

        let rest = try EntryRecovery.receive(originalID: id, participantID: person.id, into: f.bank.id, in: &f.ledger, now: now)
        XCTAssertEqual(rest.amount, 5_000)
        let settled = try XCTUnwrap(EntryRecovery.status(for: bill, in: f.ledger, now: now))
        XCTAssertTrue(settled.isSettled)
        XCTAssertFalse(try XCTUnwrap(settled.people.first).isPending)
        XCTAssertThrowsError(try EntryRecovery.receive(originalID: id, participantID: person.id, into: f.bank.id, in: &f.ledger, now: now))
    }

    func testReceiptsOverAParticipantsShareAreRejected() throws {
        var f = fixture()
        let id = try splitBill(&f)
        let person = try XCTUnwrap(f.ledger.entries.first { $0.id == id }?.recoveryParticipants?.first)
        for amount: Int64 in [4_000, 4_000] {
            var part = Entry(date: now, amount: amount, nature: .refund, accountID: f.bank.id, title: "聚餐", category: "餐饮")
            part.relatedEntryID = id
            part.recoveryParticipantID = person.id
            f.ledger.entries.append(part)
        }
        XCTAssertThrowsError(try f.ledger.validate())
    }

    func testPaidItAllForAFriendKeepsZeroShare() throws {
        var f = fixture()
        let id = try splitBill(&f, share: 0)
        let bill = try XCTUnwrap(f.ledger.entries.first { $0.id == id })
        XCTAssertEqual(bill.personalExpense, 0)
        XCTAssertEqual(EntryRecovery.pendingAmount(for: bill), 10_000)
        XCTAssertEqual(bill.recoveryParticipants?.map(\.amount), [10_000])
    }

    // MARK: 4 · 还信用卡

    func testRepaymentWordsPointAtTheCard() {
        var f = fixture()
        let huabei = Account(name: "花呗", kind: .credit, balance: -10_000, at: start)
        f.ledger.accounts.append(huabei)
        XCTAssertEqual(ManualBookkeeping.repaymentTarget(for: "还信用卡", in: f.ledger)?.id, f.credit.id)
        XCTAssertEqual(ManualBookkeeping.repaymentTarget(for: "信用卡还款", in: f.ledger)?.id, f.credit.id)
        XCTAssertEqual(ManualBookkeeping.repaymentTarget(for: "还花呗", in: f.ledger)?.id, huabei.id)
        XCTAssertEqual(ManualBookkeeping.repaymentTarget(for: "招行信用卡还款", in: f.ledger)?.id, f.credit.id)
        XCTAssertNil(ManualBookkeeping.repaymentTarget(for: "午饭", in: f.ledger))
        XCTAssertNil(ManualBookkeeping.repaymentTarget(for: "房贷还款", in: f.ledger), "a bare 还款 names no card")
        var noCard = f.ledger
        noCard.accounts.removeAll { $0.kind == .credit }
        XCTAssertNil(ManualBookkeeping.repaymentTarget(for: "还信用卡", in: noCard))
    }

    func testQuickCaptureRecordsCardRepaymentNotSpending() throws {
        var f = fixture()
        guard case .drafts(let drafts) = try QuickCapture.parse("还信用卡 2000", in: f.ledger, now: now) else {
            return XCTFail("应识别金额")
        }
        let draft = try XCTUnwrap(drafts.first)
        XCTAssertEqual(draft.nature, .repayment)
        XCTAssertEqual(draft.otherAccountID, f.credit.id)
        XCTAssertTrue(f.ledger.accounts.first { $0.id == draft.accountID }?.holdsCash == true)
        let memory = f.ledger.classificationMemory
        let ids = try QuickCapture.record(drafts, in: &f.ledger, now: now)
        XCTAssertEqual(f.ledger.classificationMemory, memory, "a repayment teaches no spending category")
        let recorded = try XCTUnwrap(f.ledger.entries.first { $0.id == ids.first })
        XCTAssertEqual(recorded.nature, .repayment)
        XCTAssertEqual(Finance.spendingAmount(recorded, ledger: f.ledger), 0)

        var noCard = fixture().ledger
        noCard.accounts.removeAll { $0.kind == .credit }
        guard case .drafts(let plain) = try QuickCapture.parse("还信用卡 2000", in: noCard, now: now) else { return XCTFail() }
        XCTAssertEqual(plain.first?.nature, .expense)
    }

    // MARK: 5 · 投资转回现金

    func testInvestmentBackToCashTransferSavesAsRedemption() throws {
        var f = fixture()
        let before = Finance.spendableBreakdown(f.ledger, now: now).available
        let change = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 40_000, accountID: f.fund.id, destinationAccountID: f.wallet.id, date: now),
            in: f.ledger, now: now)
        let draft = try XCTUnwrap(added(change))
        XCTAssertEqual(draft.nature, .investSell)
        XCTAssertEqual(draft.accountID, f.wallet.id)
        XCTAssertEqual(draft.otherAccountID, f.fund.id)
        XCTAssertEqual(draft.savingsSide, .spendable)
        try change.apply(to: &f.ledger)
        XCTAssertEqual(Finance.spendableBreakdown(f.ledger, now: now).available, before + 40_000)
    }

    func testCashToCardTransferStillSavesAsRepayment() throws {
        let f = fixture()
        let change = try EntrySaveMapper.makeChange(
            EntrySaveInput(type: .transfer, amountCents: 40_000, accountID: f.bank.id, destinationAccountID: f.credit.id, date: now),
            in: f.ledger, now: now)
        XCTAssertEqual(added(change)?.nature, .repayment)
        XCTAssertEqual(added(change)?.accountID, f.bank.id)
        XCTAssertEqual(added(change)?.otherAccountID, f.credit.id)
    }
}
