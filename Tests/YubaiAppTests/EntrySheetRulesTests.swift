import XCTest
import YubaiCore
import YubaiDesignSystem
@testable import YubaiApp

/// 记一笔's rules: which 转账 is 存入, and when 记下 needs a category.
@MainActor
final class EntrySheetRulesTests: XCTestCase {
    private let now = Dates.parse("2026-11-23 14:20:00")!

    private func ledger() -> (Ledger, bank: Account, bank2: Account, credit: Account, invest: Account, invest2: Account) {
        let start = Dates.parse("2026-11-01")!
        var ledger = Ledger()
        let bank = Account(name: "招行", kind: .bank, balance: 1_000_000, at: start)
        let bank2 = Account(name: "工行", kind: .bank, balance: 1_000_000, at: start)
        let credit = Account(name: "信用卡", kind: .credit, at: start)
        let invest = Account(name: "基金", kind: .investment, balance: 100_000, at: start)
        let invest2 = Account(name: "养老", kind: .investment, at: start)
        ledger.accounts = [bank, bank2, credit, invest, invest2]
        return (ledger, bank, bank2, credit, invest, invest2)
    }

    private func transfer(_ from: Account, _ to: Account) -> EntrySheetDraft {
        var draft = EntrySheetDraft()
        draft.type = .transfer
        draft.accountID = from.id
        draft.destinationID = to.id
        draft.expression = EntryAmountExpression(cents: 20_000)
        return draft
    }

    func testOnlyCashOrBankIntoInvestmentIsDeposit() {
        let (ledger, bank, bank2, credit, invest, invest2) = ledger()
        XCTAssertTrue(EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(bank, invest), now: now).savesAsDeposit)
        XCTAssertFalse(EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(bank, bank2), now: now).savesAsDeposit)
        XCTAssertFalse(EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(credit, invest), now: now).savesAsDeposit)
        XCTAssertFalse(EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(invest2, invest), now: now).savesAsDeposit)
    }

    func testCreditIntoInvestmentSavesAsATransfer() {
        let (ledger, _, _, credit, invest, _) = ledger()
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(credit, invest), now: now)
        XCTAssertTrue(model.save())
        XCTAssertNil(model.failure)
        XCTAssertEqual(model.ledger.entries.last?.nature, .transfer)
    }

    func testDepositDraftIsReadAsTransferAndDoesNotCarryToOtherAccounts() {
        let (ledger, bank, bank2, credit, invest, _) = ledger()
        var draft = transfer(bank, bank2)
        draft.type = .deposit
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now)
        XCTAssertEqual(model.draft.type, .transfer)
        XCTAssertTrue(model.savesAsDeposit, "a bill read back stays as it was saved")
        model.selectAccount(invest.id, destination: true)
        XCTAssertTrue(model.savesAsDeposit, "招行 → 基金 decided afresh")
        model.selectAccount(credit.id, destination: false)
        XCTAssertFalse(model.savesAsDeposit, "信用卡 → 基金 is a 转账")
    }

    func testEditedDepositKeepsNatureUntilAnAccountChanges() {
        let (ledger, bank, _, credit, invest, _) = ledger()
        var buy = Entry(date: now, amount: 30_000, nature: .investBuy, accountID: bank.id, title: "定投", category: "内部移动")
        buy.otherAccountID = invest.id
        let draft = EntrySheetDraft(prefill: QuickEntryPrefill(copying: buy, date: now, keepLink: true), ledger: ledger)
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now, editingID: buy.id)
        XCTAssertEqual(model.draft.type, .transfer)
        XCTAssertTrue(model.savesAsDeposit)
        model.selectAccount(credit.id, destination: false)
        XCTAssertFalse(model.savesAsDeposit)
    }

    func testMonthlyDepositIntoInvestmentCanRepeat() {
        let (ledger, bank, bank2, _, invest, _) = ledger()
        XCTAssertTrue(EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(bank, invest), now: now).canRepeat)
        XCTAssertFalse(EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(bank, bank2), now: now).canRepeat)
    }

    private func expense(_ account: Account, purpose: String = "") -> EntrySheetDraft {
        var draft = EntrySheetDraft()
        draft.accountID = account.id
        draft.purpose = purpose
        draft.date = now
        draft.expression = EntryAmountExpression(cents: 2_800)
        return draft
    }

    func testSaveNeedsACategory() {
        let (ledger, bank, _, _, _, _) = ledger()
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: expense(bank), now: now)
        XCTAssertFalse(model.save())
        XCTAssertTrue(model.needsCategory)
        XCTAssertEqual(model.blockedSave(), .category)
        model.select(category: "吃饭")
        XCTAssertTrue(model.save())
    }

    func testAStaleSuggestionIsNeverSaved() {
        let (ledger, bank, _, _, _, _) = ledger()
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: expense(bank, purpose: "zzqx"), now: now)
        // A guess made for other words, still on screen when 记下 is pressed.
        model.suggestion = CategoryAssignment(category: "交通")
        XCTAssertFalse(model.save())
        XCTAssertEqual(model.blockedSave(), .category)
    }

    func testEditingAsksAgainAfterDirectionChangeOrClearing() {
        let (ledger, bank, _, _, _, _) = ledger()
        var pending = expense(bank)
        pending.category = nil
        let untouched = EntrySheetViewModel(fixtureLedger: ledger, draft: pending, now: now, editingID: UUID())
        XCTAssertNil(untouched.blockedSave(), "an untouched 待整理 bill saves as it was")
        untouched.select(.income)
        untouched.draft.expression = EntryAmountExpression(cents: 2_800)
        XCTAssertEqual(untouched.blockedSave(), .category)

        var picked = expense(bank)
        picked.category = "吃饭"
        let cleared = EntrySheetViewModel(fixtureLedger: ledger, draft: picked, now: now, editingID: UUID())
        XCTAssertNil(cleared.blockedSave())
        cleared.toggle(category: "吃饭")
        XCTAssertEqual(cleared.blockedSave(), .category)
    }

    func testEditingATransferIntoAnExpenseAsksForACategory() {
        let (ledger, bank, _, _, invest, _) = ledger()
        var buy = Entry(date: now, amount: 30_000, nature: .investBuy, accountID: bank.id, title: "定投", category: "内部移动")
        buy.otherAccountID = invest.id
        let draft = EntrySheetDraft(prefill: QuickEntryPrefill(copying: buy, date: now, keepLink: true), ledger: ledger)
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now, editingID: buy.id)
        XCTAssertNil(model.blockedSave())
        model.select(.expense)
        XCTAssertEqual(model.blockedSave(), .category, "a 转账 turned 支出 is not an untouched 待整理 bill")
    }

    func testACopiedDepositDecidesByItsAccounts() {
        let (ledger, bank, bank2, _, _, _) = ledger()
        var saved = Entry(date: now, amount: 30_000, nature: .transfer, accountID: bank.id, title: "存起来", category: "内部移动")
        saved.otherAccountID = bank2.id
        saved.intoFixedSavings = true
        let prefill = QuickEntryPrefill(copying: saved, date: now)
        let edit = EntrySheetViewModel(fixtureLedger: ledger, draft: EntrySheetDraft(prefill: prefill, ledger: ledger), now: now, editingID: saved.id)
        XCTAssertTrue(edit.savesAsDeposit, "editing keeps it 存入")
        var copy = EntrySheetDraft(prefill: prefill, ledger: ledger)
        copy.keptRoute = copy.keptRoute.map { EntryKeptRoute(accountID: $0.accountID, destinationID: $0.destinationID, nature: $0.nature, intoFixedSavings: $0.intoFixedSavings, deposit: nil) }
        XCTAssertFalse(EntrySheetViewModel(fixtureLedger: ledger, draft: copy, now: now).savesAsDeposit, "再记一笔 招行 → 工行 is a 转账")
    }

    func testReorderKeepsHiddenCategoriesInTheirSlots() {
        var (ledger, bank, _, _, _, _) = ledger()
        ledger.categories = ["甲", "乙", "丙", "丁"].map { YubaiCore.Category($0) }
        ledger.categories[1].hidden = true
        ledger.preferences.categoryOrder = ["甲", "乙", "丙", "丁"].map { CategoryNamespace.key($0, income: false) }
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: expense(bank), now: now)
        model.reorderVisibleCategories(["丁", "甲", "丙"], income: false)
        XCTAssertEqual(model.ledger.categoryOrder(income: false), ["丁", "乙", "甲", "丙"])
    }

    func testDraftFollowsACategoryOnlyInItsOwnDirection() {
        let (ledger, bank, _, _, _, _) = ledger()
        var draft = expense(bank)
        draft.category = "其他"
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now)
        XCTAssertTrue(model.draftUses(category: "其他", income: false))
        XCTAssertFalse(model.draftUses(category: "其他", income: true))
    }

    func testInvestmentBuyDefaultsToSpendableAndBlocksWhenReserveShort() {
        var (ledger, bank, _, _, invest, _) = ledger()
        ledger.fixedSavings = 10_000
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(bank, invest), now: now)
        XCTAssertEqual(model.investmentDirection, .buy)
        XCTAssertEqual(model.effectiveSavingsSide, .spendable)
        XCTAssertTrue(model.canSave)

        model.selectSavingsSide(.savings)
        XCTAssertTrue(model.reserveShortageForInvestment)
        XCTAssertFalse(model.canSave)
        XCTAssertEqual(model.blockedSave(), .reserveInsufficient)
        XCTAssertFalse(model.save())

        ledger.fixedSavings = 50_000
        let funded = EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(bank, invest), now: now)
        funded.selectSavingsSide(.savings)
        XCTAssertFalse(funded.reserveShortageForInvestment)
        XCTAssertTrue(funded.canSave)
        XCTAssertTrue(funded.save())
        XCTAssertEqual(funded.ledger.entries.last?.savingsSide, .savings)
        XCTAssertEqual(funded.ledger.entries.last?.fromReserve, true)
    }

    func testInvestmentRedeemSavingsSideSavesIntoFixedSavings() {
        let (ledger, bank, _, _, invest, _) = ledger()
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: transfer(invest, bank), now: now)
        XCTAssertEqual(model.investmentDirection, .redeem)
        XCTAssertEqual(model.effectiveSavingsSide, .spendable)
        model.selectSavingsSide(.savings)
        XCTAssertTrue(model.save())
        XCTAssertEqual(model.ledger.entries.last?.savingsSide, .savings)
        XCTAssertEqual(model.ledger.entries.last?.intoFixedSavings, true)
    }

    func testSubcategoryToggleInlineAddAndPreExpandedCategoryPanel() {
        var (ledger, bank, _, _, _, _) = ledger()
        var food = YubaiCore.Category("餐饮")
        food.subcategories = ["午餐", "晚餐"]
        let other = YubaiCore.Category("其他")
        ledger.categories = [food, other]
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: expense(bank), now: now)

        model.toggle(category: "餐饮")
        XCTAssertEqual(model.draft.category, "餐饮")
        XCTAssertEqual(model.subcategories, ["午餐", "晚餐"])
        XCTAssertNil(model.draft.subcategory)

        model.toggle(subcategory: "午餐")
        XCTAssertEqual(model.draft.subcategory, "午餐")
        model.toggle(subcategory: "午餐")
        XCTAssertNil(model.draft.subcategory)

        XCTAssertTrue(model.addSubcategory("夜宵"))
        XCTAssertEqual(model.draft.subcategory, "夜宵")
        XCTAssertTrue(model.subcategories.contains("夜宵"))

        model.openCategoryPanel()
        XCTAssertTrue(model.categoryPanel)
        XCTAssertEqual(model.expandedCategory, "餐饮")
        model.dismissCategoryPanel()

        model.toggle(category: "其他")
        XCTAssertTrue(model.subcategories.isEmpty)
        model.openCategoryPanel()
        XCTAssertNil(model.expandedCategory)
    }

    func testOpenCategoryPanelClosesActiveDrawers() {
        let (ledger, bank, _, _, _, _) = ledger()
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: expense(bank), now: now)
        for drawer: EntryDrawer in [.purpose, .subcategory, .split, .lend, .calendar, .more] {
            model.drawer = drawer
            model.openCategoryPanel()
            XCTAssertTrue(model.categoryPanel)
            XCTAssertNil(model.drawer, "Opening 全部分类 must close \(drawer) so no hidden text field keeps keyboard focus")
            model.dismissCategoryPanel()
        }
    }

    // YHU-35: a bill read back shows 从 → 到 as the money went.
    func testEditedRedemptionShowsInvestmentAsSourceAndStaysARedemption() {
        var (ledger, bank, bank2, _, invest, _) = ledger()
        var sell = Entry(date: now, amount: 20_000, nature: .investSell, accountID: bank.id, title: "赎回", category: "内部移动")
        sell.otherAccountID = invest.id
        sell.savingsSide = .spendable
        ledger.entries.append(sell)
        let draft = EntrySheetDraft(prefill: QuickEntryPrefill(copying: sell, date: now, keepLink: true), ledger: ledger)
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now, editingID: sell.id)
        XCTAssertEqual(model.draft.accountID, invest.id, "从 基金")
        XCTAssertEqual(model.draft.destinationID, bank.id, "到 招行")
        XCTAssertEqual(model.investmentDirection, .redeem)
        model.selectAccount(bank2.id, destination: true)
        XCTAssertEqual(model.investmentDirection, .redeem, "another cash account is still a 赎回, never a 申购")
        XCTAssertFalse(model.savesAsDeposit)
    }

    func testEditedRedemptionPreviewDoesNotCountTheBillTwice() {
        var (ledger, bank, _, _, invest, _) = ledger()
        var sell = Entry(date: now, amount: 20_000, nature: .investSell, accountID: bank.id, title: "赎回", category: "内部移动")
        sell.otherAccountID = invest.id
        sell.savingsSide = .spendable
        ledger.entries.append(sell)
        let draft = EntrySheetDraft(prefill: QuickEntryPrefill(copying: sell, date: now, keepLink: true), ledger: ledger)
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now, editingID: sell.id)
        let unchanged = Finance.funds(ledger, now: now).spendable.rawR
        XCTAssertEqual(model.investmentPreviewText?.text, "还能花 " + Money.text(unchanged, currency: false))
    }

    func testEditedLendWithAnotherCashAccountKeepsTheBorrower() throws {
        var (ledger, bank, bank2, _, _, _) = ledger()
        let lent = try LendingOperations.lend(30_000, from: bank.id, to: "小王", in: &ledger, date: now, now: now)
        let borrower = try XCTUnwrap(lent.otherAccountID)
        let draft = EntrySheetDraft(prefill: QuickEntryPrefill(copying: lent, date: now, keepLink: true), ledger: ledger)
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now, editingID: lent.id)
        XCTAssertEqual(model.draft.destinationID, borrower)
        model.selectAccount(bank2.id, destination: false)
        XCTAssertEqual(model.draft.accountID, bank2.id)
        XCTAssertEqual(model.draft.destinationID, borrower, "the person stays; only the cash account changed")
    }

    func testEditedLoanRecoveryTurnedIncomeLeavesTheBorrower() throws {
        var (ledger, bank, _, _, _, _) = ledger()
        _ = try LendingOperations.lend(30_000, from: bank.id, to: "小王", in: &ledger, date: now, now: now)
        let back = try XCTUnwrap(LendingOperations.recover(10_000, from: XCTUnwrap(ledger.accounts.first { $0.kind == .receivable }?.id),
                                                           into: bank.id, in: &ledger, now: now).first)
        let borrower = try XCTUnwrap(back.otherAccountID)
        let draft = EntrySheetDraft(prefill: QuickEntryPrefill(copying: back, date: now, keepLink: true), ledger: ledger)
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now, editingID: back.id)
        XCTAssertEqual(model.draft.accountID, borrower, "从 小王")
        XCTAssertEqual(model.draft.destinationID, bank.id)
        model.selectAccount(bank.id, destination: true)
        XCTAssertEqual(model.draft.accountID, borrower, "the person stays while it is still a route")
        model.select(.income)
        XCTAssertNotEqual(model.draft.accountID, borrower, "a 收入 never lands on 借出待收")
        XCTAssertTrue(model.account(model.draft.accountID)?.kind != .receivable)
    }

    func testCardRepaymentWordsOfferARepayment() {
        let (ledger, bank, _, credit, _, _) = ledger()
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: expense(bank, purpose: "还信用卡"), now: now)
        XCTAssertEqual(model.repaymentTarget?.id, credit.id)
        model.switchToRepayment()
        XCTAssertEqual(model.draft.type, .transfer)
        XCTAssertEqual(model.draft.accountID, bank.id)
        XCTAssertEqual(model.draft.destinationID, credit.id)
        XCTAssertEqual(model.draft.purpose, "还信用卡")
        XCTAssertNil(model.repaymentTarget)
        XCTAssertTrue(model.save())
        XCTAssertEqual(model.ledger.entries.last?.nature, .repayment)
        XCTAssertNil(EntrySheetViewModel(fixtureLedger: ledger, draft: expense(bank, purpose: "午饭"), now: now).repaymentTarget)
    }

    func testPersonalShareCanBeZero() {
        let (ledger, bank, _, _, _, _) = ledger()
        var draft = expense(bank)
        draft.exception = .split
        let model = EntrySheetViewModel(fixtureLedger: ledger, draft: draft, now: now)
        XCTAssertEqual(model.myShare, 1_400, "untouched: split evenly")
        model.drawer = .split
        model.pressAmountKey("0")
        XCTAssertEqual(model.myShare, 0, "paid it all for a friend")
        XCTAssertEqual(model.shareText, "0")
        model.pressAmountKey("⌫")
        XCTAssertEqual(model.myShare, 1_400, "cleared: back to an even split")
        XCTAssertEqual(model.shareText, "", "the field shows its placeholder, not a 0 it no longer means")
    }
}
