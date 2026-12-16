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

    // MARK: 评审返修（第 1 轮）

    func testSetNatureCannotTurnARowIntoASingleLegMove() throws {
        let ctx = AssistantFixtures.context()
        let coffee = ctx.ledger.entries[1] // an unlinked card payment
        let missing: JSONValue = .object(["reason": .string("这笔是还信用卡"), "items": .array([.object([
            "kind": .string("set_nature"), "entry": .string(coffee.id.uuidString), "nature": .string("repayment")])])])
        XCTAssertThrowsError(try ProposalTool.entryChanges.propose(missing, ctx)) { error in
            XCTAssertTrue(error.localizedDescription.contains("另一边"), error.localizedDescription)
        }
        let stray: JSONValue = .object(["reason": .string("改回支出"), "items": .array([.object([
            "kind": .string("set_nature"), "entry": .string(coffee.id.uuidString), "nature": .string("expense"),
            "other_account": .string(ctx.ledger.accounts[2].id.uuidString)])])])
        XCTAssertThrowsError(try ProposalTool.entryChanges.propose(stray, ctx))
        // With the card named, the row becomes a whole repayment.
        let named: JSONValue = .object(["reason": .string("这笔是还信用卡"), "items": .array([.object([
            "kind": .string("set_nature"), "entry": .string(coffee.id.uuidString), "nature": .string("repayment"),
            "other_account": .string(ctx.ledger.accounts[2].id.uuidString)])])])
        var applied = ctx.ledger
        try ProposalTool.entryChanges.propose(named, ctx).apply(to: &applied)
        XCTAssertEqual(applied.entries[1].nature, .repayment)
        XCTAssertEqual(applied.entries[1].otherAccountID, ctx.ledger.accounts[2].id)

        // Core: an assistant change set cannot write a single leg either; statement organizing still can.
        for nature in Nature.allCases where nature.paired && !nature.inflow {
            var change = ChangeSet(source: "问余白", reason: "改性质", items: [.setNature(entry: coffee.id, nature: nature, otherAccount: nil)])
            change.createdAt = ctx.now
            var copy = ctx.ledger
            XCTAssertThrowsError(try change.apply(to: &copy), nature.rawValue)
        }
        var organizing = ChangeSet(source: "按商户整理", reason: "还款", items: [.setNature(entry: coffee.id, nature: .repayment, otherAccount: nil)])
        organizing.createdAt = ctx.now
        var copy = ctx.ledger
        XCTAssertNoThrow(try organizing.apply(to: &copy))
    }

    func testProposedTransferIsRoutedByAccountKinds() throws {
        let base = AssistantFixtures.context()
        var ledger = base.ledger
        let fund = Account(name: "合成基金", kind: .investment, balance: 50_000, at: Dates.addDays(-100, to: base.now))
        ledger.accounts.append(fund)
        let ctx = ToolContext(ledger: ledger, now: base.now, confirmedEntryAmount: 3000)
        let bank = ledger.accounts[0].id, credit = ledger.accounts[2].id
        func draft(_ account: UUID, _ other: UUID, nature: String = "transfer") throws -> EntryDraft {
            let args: JSONValue = .object(["reason": .string("转一笔"), "title": .string("转账"), "amount": .string("30"),
                                           "date": .string("2026-06-15"), "account": .string(account.uuidString),
                                           "other_account": .string(other.uuidString), "nature": .string(nature)])
            let change = try ProposalTool.entry.propose(args, ctx)
            guard case .addEntry(let draft)? = change.items.first else { throw YubaiError.invalid("missing draft") }
            var copy = ledger; XCTAssertNoThrow(try change.confirmingAmounts().apply(to: &copy))
            return draft
        }
        let buy = try draft(bank, fund.id)
        XCTAssertEqual(buy.nature, .investBuy); XCTAssertEqual(buy.savingsSide, .spendable)
        XCTAssertEqual(buy.accountID, bank); XCTAssertEqual(buy.otherAccountID, fund.id)
        let sell = try draft(fund.id, bank)
        XCTAssertEqual(sell.nature, .investSell); XCTAssertEqual(sell.savingsSide, .spendable)
        XCTAssertEqual(sell.accountID, bank); XCTAssertEqual(sell.otherAccountID, fund.id)
        XCTAssertEqual(try draft(bank, credit).nature, .repayment)
        XCTAssertEqual(try draft(bank, ledger.accounts[1].id).nature, .transfer)
        XCTAssertThrowsError(try draft(credit, fund.id))
    }

    func testApprovalDetailsUseDisplayWordsAndCountOnlyItems() throws {
        let ctx = AssistantFixtures.context()
        var ledger = ctx.ledger
        let ids = (0..<4).map { index -> UUID in
            let row = Entry(date: Dates.addDays(-index, to: ctx.now), amount: 1000 + Int64(index), accountID: ledger.accounts[0].id,
                            title: "星巴克", category: Classification.pendingCategory)
            ledger.entries.append(row); return row.id
        }
        var change = ChangeSet(source: "问余白", reason: "归类", items: ids.map { .setCategory(entry: $0, category: "餐饮") })
        change.createdAt = ctx.now
        let card = AskApproval.make(change, ledger: ledger, now: ctx.now)
        XCTAssertTrue(card.needsExpansion)
        XCTAssertFalse(card.details.joined().contains(Classification.pendingCategory), "\(card.details)")
        XCTAssertTrue(card.details.allSatisfy { $0.contains(Classification.displayCategory(Classification.pendingCategory) + " → 餐饮") }, "\(card.details)")

        // Two new entries plus a link: three items, no 合计 line among them.
        let bank = ledger.accounts[0].id
        let drafts = (0..<2).map { EntryDraft(date: ctx.now, amount: 500 + Int64($0), accountID: bank, title: "便利店") }
        var mixed = ChangeSet(source: "问余白", reason: "补记", items: drafts.map { .addEntry($0) } + [.setPurpose(entry: ids[0], text: "提神")])
        mixed.createdAt = ctx.now
        let mixedCard = AskApproval.make(mixed, ledger: ledger, now: ctx.now)
        XCTAssertEqual(mixedCard.details.count, 3)
        XCTAssertFalse(mixedCard.details.contains { $0.hasPrefix("合计") })

        // Two pairings touch four records: the facts list cuts one, so the card opens the rest.
        var pairs = ChangeSet(source: "问余白", reason: "重复", items: [.markDuplicate(entry: ids[0], of: ids[1]), .markDuplicate(entry: ids[2], of: ids[3])])
        pairs.createdAt = ctx.now
        let pairCard = AskApproval.make(pairs, ledger: ledger, now: ctx.now)
        XCTAssertEqual(pairCard.details.count, 2)
        XCTAssertTrue(pairCard.needsExpansion)

        // A new two-sided move names both accounts.
        var move = EntryDraft(date: ctx.now, amount: 3000, nature: .repayment, accountID: bank, title: "还信用卡")
        move.otherAccountID = ledger.accounts[2].id
        let line = ChangeSet(source: "问余白", reason: "还款", items: [.addEntry(move)]).preview(in: ledger)[0]
        XCTAssertTrue(line.contains(ledger.accountName(bank) + " → " + ledger.accountName(ledger.accounts[2].id)), line)
    }

    func testRentDueDaysAtMonthEnds() throws {
        let rent = Rent(monthlyTotal: 300_000, personalShare: 150_000, startDate: Dates.parse("2026-01-01")!,
                        nextDueDate: Dates.parse("2026-01-31")!, monthsPerPayment: 1)
        XCTAssertEqual(rent.paymentDueDay(for: Dates.parse("2026-02-10")!), Dates.parse("2026-02-28")!)
        XCTAssertEqual(rent.paymentDueDay(for: Dates.parse("2026-04-01")!), Dates.parse("2026-04-30")!)
        XCTAssertEqual(rent.paymentDueDay(for: Dates.parse("2028-02-01")!), Dates.parse("2028-02-29")!)
        XCTAssertEqual(rent.paymentDueDay(for: Dates.parse("2025-12-31")!), Dates.parse("2025-12-31")!)
    }

    func testLinkRentStopsAtTheEndDate() throws {
        var (l, rent, payment) = rentLedger()
        l.rents[0].endDate = Dates.parse("2026-10-10")!
        var change = ChangeSet(source: "问余白", reason: "这笔是房租", items: [.linkRent(entry: payment.id, rent: rent.id, period: Dates.parse("2026-10-01")!)])
        change.createdAt = day
        XCTAssertThrowsError(try change.apply(to: &l))
    }

    // MARK: 评审返修（第 2 轮）

    func testNamedMovesNeverFlipDirectionOrKind() throws {
        let base = AssistantFixtures.context()
        var ledger = base.ledger
        let opened = Dates.addDays(-100, to: base.now)
        let fund = Account(name: "合成基金", kind: .investment, balance: 50_000, at: opened)
        let friend = Account(name: "借给朋友", kind: .receivable, balance: 20_000, at: opened)
        ledger.accounts += [fund, friend]
        let ctx = ToolContext(ledger: ledger, now: base.now, confirmedEntryAmount: 3000)
        let bank = ledger.accounts[0].id, cash = ledger.accounts[1].id, credit = ledger.accounts[2].id
        func propose(_ nature: String, _ account: UUID, _ other: UUID) throws -> EntryDraft {
            let args: JSONValue = .object(["reason": .string("资金移动"), "title": .string("资金移动"), "amount": .string("30"),
                                           "date": .string("2026-06-15"), "account": .string(account.uuidString),
                                           "other_account": .string(other.uuidString), "nature": .string(nature)])
            let change = try ProposalTool.entry.propose(args, ctx)
            guard case .addEntry(let draft)? = change.items.first else { throw YubaiError.invalid("missing draft") }
            return draft
        }
        // Swapped or mistyped accounts are refused, never turned into the opposite move.
        for (nature, account, other) in [("investSell", fund.id, bank), ("investBuy", fund.id, bank), ("repayment", credit, bank),
                                         ("borrow", credit, bank), ("loanReturn", credit, bank), ("lend", friend.id, bank),
                                         ("loanRecovery", friend.id, bank), ("repayment", bank, fund.id), ("investBuy", bank, credit)] {
            XCTAssertThrowsError(try propose(nature, account, other), "\(nature) \(account == bank ? "bank" : "other")")
        }
        // The right order keeps the named move.
        let sell = try propose("investSell", bank, fund.id)
        XCTAssertEqual(sell.nature, .investSell); XCTAssertEqual(sell.accountID, bank); XCTAssertEqual(sell.otherAccountID, fund.id)
        XCTAssertEqual(try propose("loanReturn", bank, credit).nature, .loanReturn)
        XCTAssertEqual(try propose("repayment", bank, credit).nature, .repayment)
        XCTAssertEqual(try propose("borrow", bank, credit).nature, .borrow)
        XCTAssertEqual(try propose("lend", bank, friend.id).nature, .lend)
        // Only 转账 is decided by the account kinds.
        XCTAssertEqual(try propose("transfer", bank, fund.id).nature, .investBuy)
        XCTAssertEqual(try propose("transfer", fund.id, bank).nature, .investSell)
        XCTAssertEqual(try propose("transfer", bank, credit).nature, .repayment)
        XCTAssertEqual(try propose("transfer", credit, bank).nature, .borrow)
        // 申购 between two cash-like accounts (bank → 余额宝) is an own-account transfer.
        XCTAssertEqual(try propose("investBuy", bank, cash).nature, .transfer)
    }
}
