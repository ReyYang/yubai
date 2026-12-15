import XCTest
@testable import YubaiCore

/// 问余白改账契约 (YHU-38): two-sided moves name both accounts, rent links settle the real due day,
/// and 确认 reports what it actually did.
final class ChangeSetContractTests: XCTestCase {
    // MARK: 1. 双边资金移动必须两侧账户齐全

    private func repaymentArgs(_ ctx: ToolContext, other: UUID? = nil, nature: String = "repayment") -> JSONValue {
        var fields: [String: JSONValue] = ["reason": .string("还信用卡"), "title": .string("还信用卡"), "amount": .string("30"),
                                           "date": .string("2026-06-15"), "account": .string(ctx.ledger.accounts[0].id.uuidString),
                                           "nature": .string(nature)]
        if let other { fields["other_account"] = .string(other.uuidString) }
        return .object(fields)
    }

    func testProposedRepaymentWithoutCardAsksForTheOtherSide() throws {
        let base = AssistantFixtures.context()
        let ctx = ToolContext(ledger: base.ledger, now: base.now, confirmedEntryAmount: 3000)
        XCTAssertThrowsError(try ProposalTool.entry.propose(repaymentArgs(ctx), ctx)) { error in
            XCTAssertTrue(error.localizedDescription.contains("另一边"), error.localizedDescription)
        }
        // Every two-sided nature, not just 还款.
        for nature in ["transfer", "investBuy", "lend"] {
            XCTAssertThrowsError(try ProposalTool.entry.propose(repaymentArgs(ctx, nature: nature), ctx), nature)
        }
        // The same account on both sides, or an unknown one, is not a second side.
        XCTAssertThrowsError(try ProposalTool.entry.propose(repaymentArgs(ctx, other: ctx.ledger.accounts[0].id), ctx))
        XCTAssertThrowsError(try ProposalTool.entry.propose(repaymentArgs(ctx, other: UUID()), ctx))
        // A plain expense never carries a second account.
        XCTAssertThrowsError(try ProposalTool.entry.propose(repaymentArgs(ctx, other: ctx.ledger.accounts[2].id, nature: "expense"), ctx))
    }

    func testProposedRepaymentMovesBothCashAndCardDebt() throws {
        let base = AssistantFixtures.context()
        let ctx = ToolContext(ledger: base.ledger, now: base.now, confirmedEntryAmount: 3000)
        let bank = ctx.ledger.accounts[0], credit = ctx.ledger.accounts[2]
        let change = try ProposalTool.entry.propose(repaymentArgs(ctx, other: credit.id), ctx)
        guard case .addEntry(let draft)? = change.items.first else { return XCTFail("missing draft") }
        XCTAssertEqual(draft.otherAccountID, credit.id)
        var ledger = ctx.ledger
        try change.confirmingAmounts().apply(to: &ledger)
        XCTAssertEqual(Finance.balance(bank, in: ledger, at: ctx.now), Finance.balance(bank, in: ctx.ledger, at: ctx.now) - 3000)
        XCTAssertEqual(Finance.balance(credit, in: ledger, at: ctx.now), Finance.balance(credit, in: ctx.ledger, at: ctx.now) + 3000)
    }

    func testCoreRejectsNewSingleLegMoveButKeepsImportsAndOldRows() throws {
        let base = AssistantFixtures.context()
        var ledger = base.ledger
        let bank = ledger.accounts[0].id
        let draft = EntryDraft(date: base.now, amount: 3000, amountConfirmed: true, nature: .repayment, accountID: bank, title: "还信用卡")
        for source in ["问余白", "截图记", "Siri／快捷指令"] {
            var change = ChangeSet(source: source, reason: "补记", items: [.addEntry(draft)]); change.createdAt = base.now
            var copy = ledger
            XCTAssertThrowsError(try change.apply(to: &copy), source)
            XCTAssertEqual(copy, ledger)
        }
        // A bank statement only knows its own side; the other leg is paired later.
        var imported = ChangeSet(source: "导入", reason: "导入", items: [.addEntry(draft)]); imported.createdAt = base.now
        var copy = ledger
        XCTAssertNoThrow(try imported.apply(to: &copy))
        // Rows already stored single-legged still open and accept unrelated edits.
        var legacy = Entry(date: base.now, amount: 3000, nature: .repayment, accountID: bank, title: "旧还款")
        legacy.recordedAt = base.now
        ledger.entries.append(legacy)
        XCTAssertNoThrow(try ledger.validate())
        var purpose = ChangeSet(source: "问余白", reason: "用途", items: [.setPurpose(entry: legacy.id, text: "还招行")]); purpose.createdAt = base.now
        XCTAssertNoThrow(try purpose.apply(to: &ledger))
    }

    // MARK: 2. 房租付款关联到真实到期日

    private let day = Dates.parse("2026-10-20")!
    private func rentLedger() -> (Ledger, Rent, Entry) {
        var l = Ledger(); l.accounts = [Account(name: "银行卡", balance: 5_000_000, at: Dates.parse("2026-06-01")!)]
        // 季付, due on the 15th: 7-15, 10-15, 1-15 …
        let rent = Rent(title: "房租", monthlyTotal: 300_000, personalShare: 150_000, startDate: Dates.parse("2026-07-01")!,
                        nextDueDate: Dates.parse("2026-10-15")!, monthsPerPayment: 3, receiveDay: 1)
        l.rents = [rent]
        let payment = Entry(date: Dates.parse("2026-10-15 09:00")!, amount: 900_000, accountID: l.accounts[0].id, title: "交房租", category: "居住")
        l.entries = [payment]
        return (l, rent, payment)
    }
    private func rentDue(_ l: Ledger, _ rent: Rent, on date: String) -> Bool {
        Finance.occurrences(in: l, now: day).contains { $0.rentID == rent.id && !$0.inflow && Dates.day($0.date) == Dates.parse(date)! }
    }

    func testLinkRentSettlesTheLandlordDueDayNotTheFirstOfMonth() throws {
        var (l, rent, payment) = rentLedger()
        XCTAssertTrue(rentDue(l, rent, on: "2026-10-15"))
        // The model passes the month (10-01) as it used to; the link lands on the 10-15 payment.
        var change = ChangeSet(source: "问余白", reason: "这笔是房租", items: [.linkRent(entry: payment.id, rent: rent.id, period: Dates.parse("2026-10-01")!)])
        change.createdAt = day
        XCTAssertTrue(change.preview(in: l)[0].contains("2026-10-15"))
        try change.apply(to: &l)
        XCTAssertEqual(l.entries[0].rentPeriod, Dates.parse("2026-10-15")!)
        XCTAssertFalse(rentDue(l, rent, on: "2026-10-15"), "已付的这期不能再预留")
        XCTAssertNoThrow(try l.validate())
    }

    func testLinkRentRejectsMonthWithoutPaymentAndFindsEarlierQuarters() throws {
        var (l, rent, payment) = rentLedger()
        var change = ChangeSet(source: "问余白", reason: "这笔是房租", items: [.linkRent(entry: payment.id, rent: rent.id, period: Dates.parse("2026-11-01")!)])
        change.createdAt = day
        XCTAssertThrowsError(try change.apply(to: &l))
        XCTAssertEqual(rent.paymentDueDay(for: Dates.parse("2026-07-03")!), Dates.parse("2026-07-15")!)
        XCTAssertEqual(rent.paymentDueDay(for: Dates.parse("2027-01-31")!), Dates.parse("2027-01-15")!)
        XCTAssertNil(rent.paymentDueDay(for: Dates.parse("2026-08-15")!))
        var yearly = rent; yearly.monthsPerPayment = 12
        XCTAssertEqual(yearly.paymentDueDay(for: Dates.parse("2025-10-01")!), Dates.parse("2025-10-15")!)
        XCTAssertNil(yearly.paymentDueDay(for: Dates.parse("2027-01-01")!))
    }

    func testOlderMonthStartLinksStillSettleThatMonthsPayment() throws {
        var (l, rent, _) = rentLedger()
        l.entries[0].rentID = rent.id; l.entries[0].rentPeriod = Dates.parse("2026-10-01")!
        XCTAssertFalse(rentDue(l, rent, on: "2026-10-15"))
    }

    func testRoommateShareStaysOnItsMonth() throws {
        var (l, rent, _) = rentLedger()
        let share = Entry(date: Dates.parse("2026-10-02")!, amount: 150_000, nature: .contribution, accountID: l.accounts[0].id, title: "室友房租", category: "其他收入")
        l.entries.append(share)
        var change = ChangeSet(source: "问余白", reason: "室友分摊", items: [.linkRent(entry: share.id, rent: rent.id, period: Dates.parse("2026-10-02")!)])
        change.createdAt = day
        try change.apply(to: &l)
        XCTAssertEqual(l.entries[1].rentPeriod, Dates.parse("2026-10-01")!)
    }

    // MARK: 3. 确认卡审阅全部变更并如实反馈

    func testApprovalListsEveryItemWithBeforeAndAfter() throws {
        let ctx = AssistantFixtures.context()
        let ids = ctx.ledger.entries.map(\.id)
        XCTAssertGreaterThan(ids.count, AskApproval.collapsedCount)
        let items = ids.map { ChangeItem.setPurpose(entry: $0, text: "工作") }
        var change = ChangeSet(source: "问余白", reason: "整理用途", items: items); change.createdAt = ctx.now
        let card = AskApproval.make(change, ledger: ctx.ledger, now: ctx.now)
        XCTAssertEqual(card.facts.count, AskApproval.collapsedCount)
        XCTAssertTrue(card.needsExpansion)
        XCTAssertEqual(card.details.count, ids.count)
        XCTAssertTrue(card.details.allSatisfy { $0.contains("→") }, "\(card.details)")
        let short = AskApproval.make(ChangeSet(source: "问余白", reason: "整理用途", items: Array(items.prefix(2))), ledger: ctx.ledger, now: ctx.now)
        XCTAssertFalse(short.needsExpansion)
    }

    func testConfirmReportsSkippedItemsWithReasons() throws {
        let ctx = AssistantFixtures.context()
        var ledger = ctx.ledger
        let coffee = ledger.entries[0].id, second = ledger.entries[1].id
        ledger.entries[1].deletedAt = ctx.now
        var change = ChangeSet(source: "问余白", reason: "整理用途", items: [
            .setPurpose(entry: coffee, text: "提神"), .setPurpose(entry: second, text: "加班")])
        change.createdAt = ctx.now
        let skipped = try change.apply(to: &ledger)
        XCTAssertEqual(skipped.count, 1)
        XCTAssertTrue(skipped[0].contains("记录已删除或找不到"), skipped[0])

        let partial = AskApplyOutcome(total: 2, skipped: skipped)
        XCTAssertEqual(partial, .partial(applied: 1, skipped: skipped))
        XCTAssertEqual(partial.summary(done: "已改好"), "改好 1 项，跳过 1 项")
        XCTAssertTrue(partial.message(done: "已改好").contains("记录已删除或找不到"))
        XCTAssertFalse(partial.message(done: "已改好").contains("已跳过："))

        // Nothing left to change: the same card again is 未生效, not 已改好.
        let again = try change.apply(to: &ledger)
        let none = AskApplyOutcome(total: 2, skipped: again)
        XCTAssertEqual(none.summary(done: "已改好"), "没有改动")
        XCTAssertTrue(again.contains { $0.contains("已经是这样") })
        XCTAssertEqual(AskApplyOutcome(total: 2, skipped: []).message(done: "已冲抵"), "已冲抵")
    }
}
