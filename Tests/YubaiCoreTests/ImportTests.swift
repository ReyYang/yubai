import XCTest
@testable import YubaiCore

final class ImportTests: XCTestCase {
    func ledger() -> Ledger { var l = Ledger(); l.accounts = [Account(name: "银行卡")]; return l }
    func file(_ name: String) throws -> Data { try Data(contentsOf: Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!) }
    func testQuotedCSVMultilineAndBOM() throws {
        let text = "\u{FEFF}日期,名称,金额\r\n2026-09-20,\"咖啡,\"\"双份\"\"\n第二行\",22.00\r\n"
        let rows = try CSV.parse(CSV.decode(Data(text.utf8))); XCTAssertEqual(rows.count, 2); let last = try XCTUnwrap(rows.last); XCTAssertGreaterThan(last.count, 1); if last.count > 1 { XCTAssertEqual(last[1], "咖啡,\"双份\"\n第二行") }
        XCTAssertThrowsError(try CSV.parse("a,b\n\"broken"))
    }
    func testOwnExportImportsWithoutCategoryQuestions() throws {
        var l = ledger()
        let csv = """
        "日期","金额","性质","用途","分类","小项","账户","转入账户","备注","来源"
        "2025-11-04 00:00","42.02","支出","麻辣香锅","餐饮","","银行卡","","","手动"
        "2025-11-05 00:00","600.00","收入","兼职","其他支出","","银行卡","","","手动"
        "2025-11-06 00:00","30.00","消费退款","退货","其他收入","","银行卡","","","手动"
        "2025-11-07 00:00","18.00","支出","","没分类","","银行卡","","","手动"
        "2025-11-08 00:00","50.00","支出","话费","自己起的分类","","银行卡","","","手动"

        """
        let data = Data(csv.utf8)
        let p = try BillImporter.preview(data: data, filename: "yubai.csv", accountID: l.accounts[0].id, ledger: l, accountMappings: ["银行卡": l.accounts[0].id], requireAccountMapping: true)
        XCTAssertEqual(p.rows.map(\.status), Array(repeating: .ready, count: 5))
        let waiting = p.rows.filter { CategoryMapping.needsChoice($0.sourceCategory, in: l, income: $0.entry?.nature.categoryIncome ?? false, mappings: [:]) }
        XCTAssertEqual(waiting.map(\.sourceCategory), ["自己起的分类"])
        XCTAssertEqual(p.rows[1].entry?.category, "其他收入")
        XCTAssertEqual(p.rows[2].entry?.category, "其他支出")
        XCTAssertTrue(Classification.isPending(try XCTUnwrap(p.rows[3].entry)))
        XCTAssertFalse(CategoryMapping.needsChoice("自己起的分类", in: l, income: false, mappings: ["自己起的分类": "其他支出"]))
        XCTAssertNil(CategoryMapping.known("自己起的分类", in: l, income: false))
        let mapped = try BillImporter.preview(data: data, filename: "yubai.csv", accountID: l.accounts[0].id, ledger: l, accountMappings: ["银行卡": l.accounts[0].id], requireAccountMapping: true, categoryMappings: ["自己起的分类": "其他支出"])
        _ = try BillImporter.commit(mapped, data: data, to: &l)
        XCTAssertEqual(l.activeEntries.map(\.category), ["餐饮", "其他收入", "其他支出", Classification.pendingCategory, "其他支出"])
        XCTAssertNil(CategoryMapping.known("报销", in: l, income: false), "only catch-alls cross directions")
    }

    func testOwnExportReadsSmallItemAndTransferAccounts() throws {
        var l = ledger(); l.accounts.append(Account(name: "微信零钱"))
        let csv = """
        "日期","金额","性质","用途","分类","小项","账户","转入账户","备注","来源"
        "2025-11-04 08:00","8.00","支出","包子","餐饮","早餐","银行卡","","","手动"
        "2025-11-04 22:00","30.00","支出","烧烤","餐饮","夜宵不存在","银行卡","","","手动"
        "2025-11-05 00:00","100.00","自有账户转账","","内部移动","","银行卡","微信零钱","","手动"

        """
        let p = try BillImporter.preview(data: Data(csv.utf8), filename: "yubai.csv", accountID: l.accounts[0].id, ledger: l, requireAccountMapping: true)
        XCTAssertEqual(p.rows.map(\.status), [.needsAccount, .needsAccount, .ready])
        XCTAssertEqual(p.rows[0].entry?.subcategory, "早餐")
        XCTAssertEqual(p.rows[1].entry?.category, "餐饮")
        XCTAssertNil(p.rows[1].entry?.subcategory)
        XCTAssertEqual(p.rows[2].entry?.accountID, l.accounts[0].id)
        XCTAssertEqual(p.rows[2].entry?.otherAccountID, l.accounts[1].id)
        XCTAssertEqual(p.rows.filter { CategoryMapping.needsChoice($0.sourceCategory, in: l, income: $0.entry?.nature.categoryIncome ?? false, mappings: [:]) }.count, 0)
        _ = l
    }
    func testWeChatPreambleIDsAndIncompleteRows() throws {
        let l = ledger(); let p = try BillImporter.preview(data: file("wechat.csv"), filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(p.source, "微信"); XCTAssertEqual(p.readyCount, 3)
        XCTAssertEqual(p.rows.filter { $0.status == .skipped }.count, 1)
        XCTAssertEqual(p.rows.filter { $0.status == .invalid }.count, 1)
        XCTAssertEqual(p.selectedEntries.first?.amount, 2800)
        XCTAssertEqual(p.selectedEntries.first?.category, "餐饮"); XCTAssertEqual(p.selectedEntries.first?.subcategory, "午餐")
        XCTAssertEqual(p.selectedEntries.last?.nature, .unknownIn)
    }
    func testReimportKeepsUserEditsAndDeletedTombstones() throws {
        var l = ledger(); let bytes = try file("wechat.csv")
        let first = try BillImporter.preview(data: bytes, filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l)
        let batch = try BillImporter.commit(first, data: bytes, to: &l)
        l.entries[0].amount = 2900; l.entries[0].category = "我的餐食"; l.entries[0].userEdited = true
        l.entries[1].deletedAt = Date()
        let second = try BillImporter.preview(data: bytes, filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(second.duplicateCount, 3); XCTAssertEqual(second.readyCount, 0); XCTAssertEqual(l.entries[0].amount, 2900)
        BillImporter.undo(batchID: batch.id, in: &l); XCTAssertEqual(l.activeEntries.count, 0)
        XCTAssertTrue(l.attachments.isEmpty)
    }
    func testSourceIdAmountConflictDoesNotOverwrite() throws {
        var l = ledger(); let bytes = try file("wechat.csv"); let first = try BillImporter.preview(data: bytes, filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l); _ = try BillImporter.commit(first, data: bytes, to: &l)
        let changed = String(data: bytes, encoding: .utf8)!.replacingOccurrences(of: "28.00", with: "88.00")
        let p = try BillImporter.preview(data: Data(changed.utf8), filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(p.rows.filter { $0.status == .conflict }.count, 1); XCTAssertEqual(l.entries[0].amount, 2800)
    }
    func testCrossSourceSimilarTransactionNeedsConfirmation() throws {
        var l = ledger(); var e = Entry(date: Dates.parse("2026-09-20 12:30:00")!, amount: 2800, accountID: l.accounts[0].id, title: "手动午餐"); e.source = "手动"; l.entries = [e]
        let p = try BillImporter.preview(data: file("wechat.csv"), filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(p.rows[0].status, .possibleDuplicate); XCTAssertFalse(p.rows[0].included)
    }
    func testGB18030Alipay() throws {
        let l = ledger(); let p = try BillImporter.preview(data: file("alipay-gb18030.csv"), filename: "alipay.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(p.source, "支付宝"); XCTAssertEqual(p.selectedEntries.count, 2); XCTAssertEqual(p.selectedEntries[0].amount, 123456); XCTAssertEqual(p.selectedEntries[1].nature, .refund)
    }
    func testRealXLSXZipSharedStringsAndNumericDates() throws {
        let l = ledger(); let p = try BillImporter.preview(data: file("bank.xlsx"), filename: "bank.xlsx", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(p.selectedEntries.count, 2); XCTAssertEqual(p.selectedEntries[0].amount, 3200); XCTAssertEqual(Dates.text(p.selectedEntries[0].date), "2026-09-20")
        XCTAssertEqual(p.selectedEntries[1].nature, .income)
    }
    func testCorruptedSpreadsheetIsRejected() throws {
        var data = try file("bank.xlsx"); data[45] ^= 0xFF
        XCTAssertThrowsError(try XLSX.read(data))
        XCTAssertThrowsError(try XLSX.read(Data("not a zip".utf8)))
    }
    func testBatchOf4000AndSecondImport() throws {
        var l = ledger(); let rows = (0..<4000).map { i in "2026-09-20 12:30:00,支出,\(i + 1).01,午餐\(i),bill\(i)" }
        let data = Data((["时间,收支,金额,名称,交易单号"] + rows).joined(separator: "\n").utf8)
        let start = Date(); let preview = try BillImporter.preview(data: data, filename: "4000.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(preview.selectedEntries.count, 4000); _ = try BillImporter.commit(preview, data: data, to: &l)
        let repeatImport = try BillImporter.preview(data: data, filename: "4000.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(repeatImport.duplicateCount, 4000); XCTAssertEqual(l.activeEntries.count, 4000)
        print("PERF 4000 parse + commit + reimport: \(Date().timeIntervalSince(start)) seconds")
    }
    func testIdenticalLegitimateRowsAreNotSilentlyDiscarded() throws {
        var l = ledger(); let bytes = Data("时间,收支,金额,名称\n2026-09-20,支出,10.00,早餐\n2026-09-20,支出,10.00,早餐\n".utf8)
        let p = try BillImporter.preview(data: bytes, filename: "bank.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(p.selectedEntries.count, 2); _ = try BillImporter.commit(p, data: bytes, to: &l)
        let again = try BillImporter.preview(data: bytes, filename: "bank.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(again.duplicateCount, 2)
        let distinct = Data("时间,收支,金额,名称,交易单号\n2026-09-20,支出,10.00,早餐,A\n2026-09-20,支出,10.00,早餐,B\n".utf8)
        let fresh = ledger(); XCTAssertEqual(try BillImporter.preview(data: distinct, filename: "bank.csv", accountID: fresh.accounts[0].id, ledger: fresh).selectedEntries.count, 2)
    }
    func testBankLocalIdsAreScopedToAccountAndRefundCanShareOriginalId() throws {
        var l = ledger(); l.accounts.append(Account(name: "另一银行")); let bytes = Data("时间,收支,金额,名称,交易单号\n2026-09-20,支出,10.00,早餐,1\n".utf8)
        let p = try BillImporter.preview(data: bytes, filename: "bank.csv", accountID: l.accounts[0].id, ledger: l); _ = try BillImporter.commit(p, data: bytes, to: &l)
        let second = try BillImporter.preview(data: bytes, filename: "bank2.csv", accountID: l.accounts[1].id, ledger: l); XCTAssertEqual(second.selectedEntries.count, 1)
        let refund = Data("时间,收支,金额,名称,交易单号,类型\n2026-09-21,收入,10.00,早餐退款,1,退款\n".utf8)
        XCTAssertEqual(try BillImporter.preview(data: refund, filename: "bank.csv", accountID: l.accounts[0].id, ledger: l).selectedEntries.count, 1)
    }
    func testUnsupportedCurrencyAndChangedLedgerCannotSilentlyCommit() throws {
        var l = ledger(); let foreign = Data("时间,收支,金额,名称,币种\n2026-09-20,支出,10.00,购物,USD\n".utf8)
        let p = try BillImporter.preview(data: foreign, filename: "bank.csv", accountID: l.accounts[0].id, ledger: l); XCTAssertEqual(p.rows.first?.status, .invalid)
        let data = try file("wechat.csv"); let first = try BillImporter.preview(data: data, filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l)
        _ = try BillImporter.commit(first, data: data, to: &l); let before = l
        XCTAssertThrowsError(try BillImporter.commit(first, data: data, to: &l)); XCTAssertEqual(l, before)
    }
    func testMixedPaymentMethodsRequireMappingAndPostToRealAccounts() throws {
        var l = ledger(); l.accounts.append(Account(name: "微信零钱", kind: .cash)); let bytes = try file("wechat.csv")
        let unassigned = try BillImporter.preview(data: bytes, filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l, requireAccountMapping: true)
        XCTAssertEqual(unassigned.paymentMethods, ["银行卡", "零钱"]); XCTAssertEqual(unassigned.selectedEntries.count, 0)
        XCTAssertEqual(unassigned.rows.filter { $0.status == .needsAccount }.count, 3)
        let mapping = ["银行卡": l.accounts[0].id, "零钱": l.accounts[1].id]
        let assigned = try BillImporter.preview(data: bytes, filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l, accountMappings: mapping, requireAccountMapping: true)
        XCTAssertEqual(assigned.selectedEntries.map(\.accountID), [l.accounts[1].id, l.accounts[0].id, l.accounts[1].id])
        _ = try BillImporter.commit(assigned, data: bytes, to: &l)
        let repeated = try BillImporter.preview(data: bytes, filename: "wechat.csv", accountID: l.accounts[0].id, ledger: l, accountMappings: mapping, requireAccountMapping: true)
        XCTAssertEqual(repeated.duplicateCount, 3); XCTAssertEqual(l.activeEntries.count, 3)
    }
    func testBankSeparateDebitCreditAndAmbiguousRows() throws {
        let l = ledger(); let bytes = Data("交易日期,支出金额,收入金额,摘要\n2026-09-20,32.00,,早餐\n2026-09-21,0.00,18000.00,工资\n2026-09-22,10.00,20.00,无法判定\n".utf8)
        let p = try BillImporter.preview(data: bytes, filename: "bank.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(p.selectedEntries.map(\.amount), [3200, 1800000]); XCTAssertEqual(p.selectedEntries.map(\.nature), [.expense, .income])
        XCTAssertEqual(p.rows.last?.status, .invalid)
    }
    func testWorkbook1904EpochUsesCorrectDate() throws {
        let l = ledger(); let p = try BillImporter.preview(data: file("bank-1904.xlsx"), filename: "bank-1904.xlsx", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(p.selectedEntries.count, 2); XCTAssertEqual(Dates.text(p.selectedEntries[0].date), "2026-09-20")
    }
    func testOnlyExplicitTypeFieldsSupplyNatureHints() {
        XCTAssertEqual(Classifier.classify(inflow: true, hint: "退款").nature, .refund)
        XCTAssertEqual(Classifier.classify(inflow: true, hint: "转账").nature, .unknownIn)
        XCTAssertEqual(Classifier.classify(inflow: false, hint: "信用卡还款").nature, .repayment)
        XCTAssertEqual(Classifier.classify(inflow: false).category, "待整理")
    }
    func testCSVResourceLimitsRejectHugeFieldsAndWideSheets() throws {
        XCTAssertThrowsError(try CSV.parse(String(repeating: "字", count: 33_334)))
        XCTAssertThrowsError(try CSV.parse(Array(repeating: "x", count: 257).joined(separator: ",")))
        XCTAssertThrowsError(try XLSX.readWorkbook(file("wide-invalid.xlsx")))
        XCTAssertEqual(try CSV.parse("\"\""), [[""]])
    }

    func testMoneyMarketCashToolsAreNotMisclassifiedAsInvestments() throws {
        // Single accounting liquidity criterion: cash & bank hold cash; investment/credit/receivable do not.
        XCTAssertTrue(AccountKind.cash.holdsCash)
        XCTAssertTrue(AccountKind.bank.holdsCash)
        XCTAssertFalse(AccountKind.investment.holdsCash)
        XCTAssertFalse(AccountKind.credit.holdsCash)
        XCTAssertFalse(AccountKind.receivable.holdsCash)

        for hint in ["余额宝", "余额宝转入", "零钱通", "零钱通转入", "小金库", "京东小金库转入", "朝朝宝转入", "余利宝转入", "活期宝申购", "货币基金申购"] {
            XCTAssertEqual(Classifier.classify(inflow: false, hint: hint).nature, .unknownOut, hint)
        }
        for hint in ["余额宝", "余额宝转出", "零钱通", "零钱通转出", "小金库转出", "朝朝宝转出", "余利宝转出", "活期宝赎回"] {
            XCTAssertEqual(Classifier.classify(inflow: true, hint: hint).nature, .unknownIn, hint)
        }
        for hint in ["余额宝-收益发放", "零钱通收益", "小金库收益", "货币基金利息"] {
            XCTAssertEqual(Classifier.classify(inflow: true, hint: hint).nature, .income, hint)
        }
        for hint in ["余额宝付款", "零钱通消费", "小金库商户消费"] {
            XCTAssertEqual(Classifier.classify(inflow: false, hint: hint).nature, .expense, hint)
        }

        var l = ledger()
        let csv = """
        记账日期,交易金额,交易摘要,对手信息
        2026-10-01,-500.00,余额宝转入,支付宝
        2026-10-02,+300.00,零钱通转出,微信
        2026-10-03,-200.00,小金库转入,京东
        2026-10-04,+1.23,余额宝-收益发放,天弘基金
        2026-10-05,-25.00,余额宝付款,便利店
        """
        let data = Data(csv.utf8)
        let preview = try BillImporter.preview(data: data, filename: "cash-tools.csv", accountID: l.accounts[0].id, ledger: l)
        XCTAssertEqual(preview.readyCount, 5)
        XCTAssertEqual(preview.selectedEntries.map(\.nature), [.unknownOut, .unknownIn, .unknownOut, .income, .expense])
        XCTAssertTrue(preview.selectedEntries.allSatisfy { $0.savingsSide == nil })
        _ = try BillImporter.commit(preview, data: data, to: &l)
        XCTAssertEqual(l.activeEntries.map(\.nature), [.unknownOut, .unknownIn, .unknownOut, .income, .expense])
    }

    func testFluctuatingInvestmentHintsStillClassifyAsInvestAndRespectYHU8SavingsSide() throws {
        for hint in ["理财申购", "基金申购", "基金销售", "肯特瑞", "银证转账", "证券划转", "股票买入", "黄金买入"] {
            XCTAssertEqual(Classifier.classify(inflow: false, hint: hint).nature, .investBuy, hint)
        }
        for hint in ["理财赎回", "基金赎回", "银证转账", "证券划转", "股票卖出", "黄金卖出"] {
            XCTAssertEqual(Classifier.classify(inflow: true, hint: hint).nature, .investSell, hint)
        }
        for hint in ["基金分红", "理财收益"] {
            XCTAssertEqual(Classifier.classify(inflow: true, hint: hint).nature, .income, hint)
        }

        let opening = Dates.parse("2026-11-01 00:00:00")!
        let now = Dates.parse("2026-11-20 12:00:00")!
        var l = Ledger()
        let bank = Account(name: "银行卡", kind: .bank, balance: 1_000_000, at: opening)
        l.accounts = [bank]
        l.cycleAnchor = .calendarMonth
        l.fixedSavings = 400_000
        l.savingRule = .fixed(200_000)

        let csv = """
        记账日期,交易金额,交易摘要,对手信息
        2026-11-05,-1000.00,理财申购,招行理财
        2026-11-06,-500.00,基金销售,蚂蚁基金
        2026-11-10,+300.00,理财赎回,招行理财
        """
        let data = Data(csv.utf8)
        let preview = try BillImporter.preview(data: data, filename: "invest.csv", accountID: bank.id, ledger: l)
        XCTAssertEqual(preview.selectedEntries.map(\.nature), [.investBuy, .investBuy, .investSell])
        XCTAssertTrue(preview.selectedEntries.allSatisfy { $0.savingsSide == .spendable })
        _ = try BillImporter.commit(preview, data: data, to: &l, now: now)

        let breakdown = Finance.spendableBreakdown(l, now: now)
        XCTAssertEqual(l.fixedSavingsTotal(now: now), 400_000, "Default imported investBuy/investSell uses spendable side and leaves 存着 unchanged")
        XCTAssertEqual(breakdown.depositsApplied, 0, "YHU-8: imported investBuy must never offset 本月先攒")
        XCTAssertEqual(breakdown.remainingSaving, 200_000)
        // Cash: 1,000,000 - 100,000 - 50,000 + 30,000 = 880,000; 还能花 = 880,000 - 400,000 - 200,000 = 280,000.
        XCTAssertEqual(breakdown.rawR, 280_000)
    }

    func testMappedAccountKindsDriveImportNatureOverKeywords() throws {
        let opening = Dates.parse("2026-11-01 00:00:00")!
        let now = Dates.parse("2026-11-20 12:00:00")!
        var l = Ledger()
        let bank = Account(name: "招行储蓄", kind: .bank, balance: 1_000_000, at: opening)
        let yuebao = Account(name: "余额宝", kind: .cash, balance: 500_000, at: opening)
        let fund = Account(name: "沪深300基金", kind: .investment, balance: 2_000_000, at: opening)
        let credit = Account(name: "招行信用卡", kind: .credit, balance: -100_000, at: opening)
        l.accounts = [bank, yuebao, fund, credit]
        l.cycleAnchor = .calendarMonth
        l.fixedSavings = 600_000
        l.savingRule = .fixed(200_000)

        // 1. Cash <-> Cash with misleading "理财申购" / "理财赎回" keywords MUST resolve to `.transfer` with zero funds side effects.
        let beforeCashMove = Finance.funds(l, now: now)
        let cashMoveCSV = """
        时间,收/支,金额,交易类型,转出账户,转入账户,商品
        2026-11-05 10:00:00,支出,1000.00,理财申购,招行储蓄,余额宝,余额宝转入
        2026-11-06 10:00:00,不计收支,400.00,理财赎回,余额宝,招行储蓄,余额宝转出
        """
        let cashMoveData = Data(cashMoveCSV.utf8)
        let cashMovePreview = try BillImporter.preview(data: cashMoveData, filename: "cash-move.csv", accountID: bank.id, ledger: l)
        XCTAssertEqual(cashMovePreview.readyCount, 2)
        XCTAssertEqual(cashMovePreview.selectedEntries.map(\.nature), [.transfer, .transfer])
        XCTAssertEqual(cashMovePreview.selectedEntries[0].accountID, bank.id)
        XCTAssertEqual(cashMovePreview.selectedEntries[0].otherAccountID, yuebao.id)
        XCTAssertEqual(cashMovePreview.selectedEntries[1].accountID, yuebao.id)
        XCTAssertEqual(cashMovePreview.selectedEntries[1].otherAccountID, bank.id)
        XCTAssertTrue(cashMovePreview.selectedEntries.allSatisfy { $0.savingsSide == nil && $0.category == "内部移动" })
        _ = try BillImporter.commit(cashMovePreview, data: cashMoveData, to: &l, now: now)
        let afterCashMove = Finance.funds(l, now: now)
        XCTAssertEqual(afterCashMove.cash, beforeCashMove.cash)
        XCTAssertEqual(afterCashMove.fixedSavingsTotal, beforeCashMove.fixedSavingsTotal)
        XCTAssertEqual(afterCashMove.spendable.remainingSaving, beforeCashMove.spendable.remainingSaving)
        XCTAssertEqual(afterCashMove.spendable.rawR, beforeCashMove.spendable.rawR)

        // 2. Cash <-> Investment and Cash <-> Credit with plain "转账" / "余额宝" keywords MUST follow AccountKind pairs.
        let crossKindCSV = """
        时间,类型,金额,转出账户,转入账户,摘要
        2026-11-07 10:00:00,转账,800.00,招行储蓄,沪深300基金,余额宝转入
        2026-11-08 10:00:00,转账,300.00,沪深300基金,招行储蓄,提现
        2026-11-09 10:00:00,转账,500.00,招行储蓄,招行信用卡,转账
        2026-11-10 10:00:00,转账,200.00,招行信用卡,招行储蓄,取现
        """
        let crossKindData = Data(crossKindCSV.utf8)
        let crossPreview = try BillImporter.preview(data: crossKindData, filename: "cross-kind.csv", accountID: bank.id, ledger: l)
        XCTAssertEqual(crossPreview.readyCount, 4)
        let crossEntries = crossPreview.selectedEntries
        XCTAssertEqual(crossEntries.map(\.nature), [.investBuy, .investSell, .repayment, .borrow])
        // Canonical account orientation for validation & balance deltas:
        XCTAssertEqual(crossEntries[0].accountID, bank.id); XCTAssertEqual(crossEntries[0].otherAccountID, fund.id)
        XCTAssertEqual(crossEntries[0].savingsSide, .spendable)
        XCTAssertEqual(crossEntries[1].accountID, bank.id); XCTAssertEqual(crossEntries[1].otherAccountID, fund.id)
        XCTAssertEqual(crossEntries[1].savingsSide, .spendable)
        XCTAssertEqual(crossEntries[1].delta(for: bank.id), 30_000); XCTAssertEqual(crossEntries[1].delta(for: fund.id), -30_000)
        XCTAssertEqual(crossEntries[2].accountID, bank.id); XCTAssertEqual(crossEntries[2].otherAccountID, credit.id)
        XCTAssertNil(crossEntries[2].savingsSide)
        XCTAssertEqual(crossEntries[3].accountID, bank.id); XCTAssertEqual(crossEntries[3].otherAccountID, credit.id)
        XCTAssertNil(crossEntries[3].savingsSide)
        XCTAssertEqual(crossEntries[3].delta(for: bank.id), 20_000); XCTAssertEqual(crossEntries[3].delta(for: credit.id), -20_000)
        _ = try BillImporter.commit(crossPreview, data: crossKindData, to: &l, now: now)
        XCTAssertTrue(l.activeEntries.allSatisfy { $0.category == "内部移动" })

        // Re-importing the exact same cross-kind CSV detects all 4 rows as duplicates.
        let reimport = try BillImporter.preview(data: crossKindData, filename: "cross-kind.csv", accountID: bank.id, ledger: l)
        XCTAssertEqual(reimport.duplicateCount, 4)
        XCTAssertTrue(reimport.selectedEntries.isEmpty)

        // Investment buy/sell never offset 本月先攒, and balances match exact deltas.
        let afterCross = Finance.funds(l, now: now)
        XCTAssertEqual(afterCross.spendable.depositsApplied, 0)
        XCTAssertEqual(afterCross.spendable.remainingSaving, 200_000)
        XCTAssertEqual(Finance.balance(fund, in: l, at: now), 2_050_000)
        XCTAssertEqual(Finance.balance(credit, in: l, at: now), -70_000)

        // 3. Yubai's own CSV export round-trips inflow-oriented paired rows (.investSell, .borrow) cleanly.
        let exported = LedgerBackup.entriesCSV(l)
        var fresh = Ledger()
        fresh.accounts = [bank, yuebao, fund, credit]
        let roundTrip = try BillImporter.preview(data: exported, filename: "yubai-export.csv", accountID: bank.id, ledger: fresh)
        XCTAssertEqual(roundTrip.readyCount, 6)
        XCTAssertEqual(roundTrip.selectedEntries.map(\.nature), [.transfer, .transfer, .investBuy, .investSell, .repayment, .borrow])
        _ = try BillImporter.commit(roundTrip, data: exported, to: &fresh, now: now)
        XCTAssertEqual(Finance.balance(bank, in: fresh, at: now), Finance.balance(bank, in: l, at: now))
        XCTAssertEqual(Finance.balance(yuebao, in: fresh, at: now), Finance.balance(yuebao, in: l, at: now))
        XCTAssertEqual(Finance.balance(fund, in: fresh, at: now), Finance.balance(fund, in: l, at: now))
        XCTAssertEqual(Finance.balance(credit, in: fresh, at: now), Finance.balance(credit, in: l, at: now))
    }

    func testLegacyLedgerAndImportedInvestmentRecordsDecodeWithoutRegression() throws {
        // 1. Existing schema-1 fixture continues to decode and validate cleanly.
        let schema1 = try LedgerCodec.decode(file("ledger-schema-1.json"))
        try schema1.validate()
        XCTAssertEqual(schema1.schema, 4)

        // 2. Legacy ledger with historical 余额宝 as `.investment` and pre-YHU-7 imported `.investBuy` (savingsSide == nil)
        //    decodes with zero data loss and still obeys YHU-8 open-cycle rules.
        let opening = Dates.parse("2026-11-01 00:00:00")!
        let now = Dates.parse("2026-11-20 12:00:00")!
        var legacy = Ledger()
        let bank = Account(name: "银行卡", kind: .bank, balance: 1_000_000, at: opening)
        let oldYuebao = Account(name: "旧余额宝", kind: .investment, balance: 500_000, at: opening)
        legacy.accounts = [bank, oldYuebao]
        legacy.cycleAnchor = .calendarMonth
        legacy.fixedSavings = 300_000
        legacy.savingRule = .fixed(100_000)
        var pairedLegacy = Entry(date: now, amount: 50_000, nature: .investBuy, accountID: bank.id, title: "余额宝转入", category: "内部移动")
        pairedLegacy.otherAccountID = oldYuebao.id
        pairedLegacy.source = "支付宝"
        let singleLegacy = Entry(date: now, amount: 12_345, nature: .investBuy, accountID: bank.id, title: "零钱通", category: Classification.pendingCategory)
        legacy.entries = [pairedLegacy, singleLegacy]

        let encoded = try LedgerCodec.encode(legacy)
        let decoded = try LedgerCodec.decode(encoded)
        XCTAssertEqual(decoded, legacy)
        XCTAssertEqual(decoded.entries.map(\.nature), [.investBuy, .investBuy])
        XCTAssertNil(decoded.entries[0].savingsSide)
        XCTAssertNil(decoded.entries[1].savingsSide)
        XCTAssertEqual(Finance.spendableBreakdown(decoded, now: now).depositsApplied, 0)
        XCTAssertEqual(Finance.spendableBreakdown(decoded, now: now).remainingSaving, 100_000)
    }
}
