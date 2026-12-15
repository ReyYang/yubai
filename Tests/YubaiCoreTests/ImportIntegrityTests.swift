import XCTest
@testable import YubaiCore

/// YHU-36: imports must not swallow independent payments, lose manual details,
/// strand paired records on undo, drop neutral wallet rows or double-count
/// the same payment from two sources.
final class ImportIntegrityTests: XCTestCase {
    let now = FutureLedgerFixture.now
    func d(_ text: String) -> Date { FutureLedgerFixture.d(text) }
    func csv(_ body: String, into account: UUID, of ledger: Ledger, filename: String = "流水.csv") throws -> (Data, ImportPreview) {
        let data = Data(body.utf8)
        return (data, try BillImporter.preview(data: data, filename: filename, accountID: account, ledger: ledger))
    }
    func manual(_ ledger: Ledger, purpose: String = "和朋友午饭", amount: Int64 = 3200, date: String = "2026-11-19 12:00") -> Entry {
        var row = FutureLedgerFixture.entry(ledger, date: date, amount: amount, title: purpose, category: "餐饮")
        row.purpose = purpose; row.recordedAt = now; row.userEdited = true; return row
    }

    // MARK: 1. Manual merge

    func testDifferentMerchantSameAmountStaysTwoPaymentsUntilUserConfirms() throws {
        var ledger = FutureLedgerFixture.ledger(); let original = manual(ledger); ledger.entries = [original]
        let (data, preview) = try csv("日期,金额,收支,用途\n2026-11-20 10:00,32.00,支出,某某技术有限公司\n", into: ledger.accounts[0].id, of: ledger)
        XCTAssertNil(BillImporter.manualMergeCandidate(for: try XCTUnwrap(preview.rows[0].entry), in: ledger))
        XCTAssertEqual(preview.rows[0].status, .possibleDuplicate)
        XCTAssertFalse(preview.rows[0].included)
        XCTAssertTrue(preview.rows[0].message.contains("和朋友午饭"))
        // Choosing it anyway imports a second, independent payment.
        var chosen = preview; chosen.rows[0].included = true
        _ = try BillImporter.commit(chosen, data: data, to: &ledger, now: now)
        XCTAssertEqual(ledger.activeEntries.count, 2)
        XCTAssertEqual(ledger.entries.first { $0.id == original.id }, original)
    }

    func testMergeKeepsSplitPeopleReceiptPhotoAndQuickCapture() throws {
        var ledger = FutureLedgerFixture.ledger()
        let photo = Attachment(name: "小票.jpg", data: Data("receipt".utf8))
        let alice = RecoveryParticipant(name: "小王", amount: 3000), bob = RecoveryParticipant(name: "小李", amount: 3000)
        var dinner = manual(ledger, purpose: "聚餐", amount: 9000, date: "2026-11-19 19:00")
        dinner.pendingRecovery = .split; dinner.recoveryParticipants = [alice, bob]; dinner.personalExpense = 3000
        dinner.attachmentID = photo.id
        dinner.quickCapture = QuickCaptureOrigin(merchant: "某某饭店", card: "招行", transactionDate: d("2026-11-19 19:00"), withoutOpeningApp: true)
        var collected = Entry(date: d("2026-11-19 21:00"), amount: 3000, nature: .refund, accountID: ledger.accounts[0].id, title: "小王还钱", category: "餐饮")
        collected.relatedEntryID = dinner.id; collected.recoveryParticipantID = alice.id
        ledger.attachments = [photo]; ledger.entries = [dinner, collected]
        try ledger.validate()
        let before = ledger
        let (data, preview) = try csv("日期,金额,收支,用途\n2026-11-19 19:05,90.00,支出,某某饭店\n", into: ledger.accounts[0].id, of: ledger)
        XCTAssertEqual(preview.selectedEntries.count, 1)
        let batch = try BillImporter.commit(preview, data: data, to: &ledger, now: now)
        let merged = try XCTUnwrap(ledger.entries.first { $0.id == dinner.id })
        XCTAssertEqual(merged.batchID, batch.id)
        XCTAssertEqual(merged.recoveryParticipants, [alice, bob])
        XCTAssertEqual(merged.attachmentID, photo.id)
        XCTAssertEqual(merged.quickCapture, dinner.quickCapture)
        XCTAssertEqual(ledger.activeEntries.count, 2)
        try ledger.validate()
        BillImporter.undo(batchID: batch.id, in: &ledger, now: now)
        XCTAssertEqual(ledger, before)
    }

    // MARK: 2. Undo after pairing

    private struct PairedImports { var ledger: Ledger; var outgoing: UUID; var incoming: UUID; var first: UUID; var second: UUID; var secondData: Data; var wallet: UUID }
    /// Two batches: the bank's outflow, then the wallet's inflow; then a pairing.
    private func pairedImports(recordedIn recordInSecond: Bool) throws -> PairedImports {
        var ledger = FutureLedgerFixture.ledger()
        let wallet = Account(name: "余额宝", kind: .cash, balance: 0, at: d("2026-08-01")); ledger.accounts.append(wallet)
        let (firstData, firstPreview) = try csv("日期,金额,收支,用途\n2026-11-18 10:00,500.00,支出,转出\n", into: ledger.accounts[0].id, of: ledger, filename: "银行.csv")
        let first = try BillImporter.commit(firstPreview, data: firstData, to: &ledger, now: now)
        let (secondData, secondPreview) = try csv("日期,金额,收支,用途\n2026-11-18 10:01,500.00,收入,转入\n", into: wallet.id, of: ledger, filename: "余额宝.csv")
        let second = try BillImporter.commit(secondPreview, data: secondData, to: &ledger, now: now)
        let outgoing = try XCTUnwrap(ledger.entries.first { $0.batchID == first.id }).id
        let incoming = try XCTUnwrap(ledger.entries.first { $0.batchID == second.id }).id
        let before = ledger
        _ = try ChangeSet(source: "导入整理", reason: "配对", items: [.pairTransfer(a: outgoing, b: incoming, nature: .transfer)]).apply(to: &ledger)
        if recordInSecond { ImportOrganization.recordUndo(batchID: second.id, before: before, in: &ledger) }
        XCTAssertEqual(ledger.entries.first { $0.id == incoming }?.mergedIntoID, outgoing)
        return PairedImports(ledger: ledger, outgoing: outgoing, incoming: incoming, first: first.id, second: second.id, secondData: secondData, wallet: wallet.id)
    }

    func testUndoingKeptSideBringsBackTheOtherBatchsRecord() throws {
        var fixture = try pairedImports(recordedIn: true)
        BillImporter.undo(batchID: fixture.first, in: &fixture.ledger, now: now)
        let survivor = try XCTUnwrap(fixture.ledger.entries.first { $0.id == fixture.incoming })
        XCTAssertNil(survivor.deletedAt); XCTAssertNil(survivor.mergedIntoID)
        XCTAssertEqual(fixture.ledger.activeEntries.map(\.id), [fixture.incoming])
        XCTAssertNoThrow(try fixture.ledger.validate())
    }

    func testUndoingEvidenceSideReleasesKeptRecord() throws {
        // Paired by the second batch's organizer: its undo holds the pre-pair copy.
        var recorded = try pairedImports(recordedIn: true)
        let original = try XCTUnwrap(recorded.ledger.imports.first { $0.id == recorded.second }?.undo?.entries.first)
        BillImporter.undo(batchID: recorded.second, in: &recorded.ledger, now: now)
        XCTAssertEqual(recorded.ledger.activeEntries, [original])
        // Paired by hand: nothing recorded, so the kept record drops its pairing.
        var manual = try pairedImports(recordedIn: false)
        BillImporter.undo(batchID: manual.second, in: &manual.ledger, now: now)
        let kept = try XCTUnwrap(manual.ledger.activeEntries.first)
        XCTAssertEqual(manual.ledger.activeEntries.count, 1)
        XCTAssertEqual(kept.id, manual.outgoing); XCTAssertNil(kept.otherAccountID); XCTAssertEqual(kept.nature, .unknownOut)
        XCTAssertNoThrow(try manual.ledger.validate())
    }

    func testMergeEvidenceIsNotARecentDeletion() throws {
        var fixture = try pairedImports(recordedIn: true)
        XCTAssertTrue(RecentlyDeleted.entries(in: fixture.ledger, now: now).isEmpty)
        XCTAssertThrowsError(try RecentlyDeleted.restore(fixture.incoming, in: &fixture.ledger, now: now))
        XCTAssertEqual(RecentlyDeleted.purge(in: &fixture.ledger, now: Dates.addDays(60, to: now)), 0)
        RecentlyDeleted.clear(in: &fixture.ledger)
        XCTAssertNotNil(fixture.ledger.entries.first { $0.id == fixture.incoming })
        // The fingerprint keeps re-importing the same file a duplicate.
        let again = try BillImporter.preview(data: fixture.secondData, filename: "余额宝.csv", accountID: fixture.wallet, ledger: fixture.ledger)
        XCTAssertEqual(again.duplicateCount, 1)
        // Once its kept record is gone for good, it is an ordinary deletion again.
        fixture.ledger.entries.removeAll { $0.id == fixture.outgoing }
        XCTAssertEqual(RecentlyDeleted.entries(in: fixture.ledger, now: now).map(\.id), [fixture.incoming])
        try RecentlyDeleted.restore(fixture.incoming, in: &fixture.ledger, now: now)
        XCTAssertNil(fixture.ledger.entries.first { $0.id == fixture.incoming }?.mergedIntoID)
    }

    func testUndoingBothBatchesOneAfterAnotherLeavesNothing() throws {
        var fixture = try pairedImports(recordedIn: true)
        BillImporter.undo(batchID: fixture.first, in: &fixture.ledger, now: now)
        BillImporter.undo(batchID: fixture.second, in: &fixture.ledger, now: now)
        XCTAssertTrue(fixture.ledger.entries.isEmpty); XCTAssertTrue(fixture.ledger.imports.isEmpty)
    }

    func testWholeSnapshotRestoreReleasesEvidenceOfTheRestoredRow() throws {
        var ledger = FutureLedgerFixture.ledger()
        let wallet = Account(name: "余额宝", kind: .cash, balance: 0, at: d("2026-08-01")); ledger.accounts.append(wallet)
        let hand = manual(ledger, purpose: "转出", amount: 50_000, date: "2026-11-18 09:00"); ledger.entries = [hand]
        let (firstData, firstPreview) = try csv("日期,金额,收支,用途\n2026-11-18 10:00,500.00,支出,转出\n", into: ledger.accounts[0].id, of: ledger, filename: "银行.csv")
        let first = try BillImporter.commit(firstPreview, data: firstData, to: &ledger, now: now)
        XCTAssertEqual(ledger.entries.map(\.id), [hand.id])
        let (secondData, secondPreview) = try csv("日期,金额,收支,用途\n2026-11-18 10:01,500.00,收入,转入\n", into: wallet.id, of: ledger, filename: "余额宝.csv")
        let second = try BillImporter.commit(secondPreview, data: secondData, to: &ledger, now: now)
        let incoming = try XCTUnwrap(ledger.entries.first { $0.batchID == second.id }).id
        _ = try ChangeSet(source: "导入整理", reason: "配对", items: [.pairTransfer(a: hand.id, b: incoming, nature: .transfer)]).apply(to: &ledger)
        // An older batch kept only the pre-import copy.
        let index = try XCTUnwrap(ledger.imports.firstIndex { $0.id == first.id })
        ledger.imports[index].undo?.appliedEntries = nil
        BillImporter.undo(batchID: first.id, in: &ledger, now: now)
        XCTAssertEqual(ledger.entries.first { $0.id == hand.id }, hand)
        let freed = try XCTUnwrap(ledger.entries.first { $0.id == incoming })
        XCTAssertNil(freed.deletedAt); XCTAssertNil(freed.mergedIntoID)
        XCTAssertNoThrow(try ledger.validate())
    }

    func testLegacyBatchUndoOnEitherSideDoesNotRevive() throws {
        var fixture = try pairedImports(recordedIn: false)
        for id in [fixture.first, fixture.second] {
            let i = try XCTUnwrap(fixture.ledger.imports.firstIndex { $0.id == id }); fixture.ledger.imports[i].undo = nil
        }
        BillImporter.undo(batchID: fixture.second, in: &fixture.ledger, now: now)
        let undone = try XCTUnwrap(fixture.ledger.entries.first { $0.id == fixture.incoming })
        XCTAssertNotNil(undone.deletedAt); XCTAssertNil(undone.mergedIntoID)
        XCTAssertNil(fixture.ledger.entries.first { $0.id == fixture.outgoing }?.otherAccountID)
        BillImporter.undo(batchID: fixture.first, in: &fixture.ledger, now: now)
        XCTAssertTrue(fixture.ledger.activeEntries.isEmpty)
        XCTAssertNoThrow(try fixture.ledger.validate())
        // Kept side undone first: the other batch's evidence comes back; then undoing that batch removes it.
        var other = try pairedImports(recordedIn: false)
        for id in [other.first, other.second] {
            let i = try XCTUnwrap(other.ledger.imports.firstIndex { $0.id == id }); other.ledger.imports[i].undo = nil
        }
        BillImporter.undo(batchID: other.first, in: &other.ledger, now: now)
        XCTAssertEqual(other.ledger.activeEntries.map(\.id), [other.incoming])
        BillImporter.undo(batchID: other.second, in: &other.ledger, now: now)
        XCTAssertTrue(other.ledger.activeEntries.isEmpty)
    }

    func testClearingTheKeptRecordTakesItsEvidenceAlong() throws {
        for clearing in [true, false] {
            var fixture = try pairedImports(recordedIn: true)
            let i = try XCTUnwrap(fixture.ledger.entries.firstIndex { $0.id == fixture.outgoing })
            fixture.ledger.entries[i].deletedAt = now
            XCTAssertEqual(RecentlyDeleted.entries(in: fixture.ledger, now: now).map(\.id), [fixture.outgoing])
            let later = Dates.addDays(clearing ? 1 : 40, to: now)
            if clearing { RecentlyDeleted.clear(in: &fixture.ledger) } else { RecentlyDeleted.purge(in: &fixture.ledger, now: later) }
            XCTAssertTrue(RecentlyDeleted.entries(in: fixture.ledger, now: later).isEmpty)
            XCTAssertTrue(fixture.ledger.entries.isEmpty)
        }
    }

    func testUndoKeepsEditsMadeAfterTheImport() throws {
        var ledger = FutureLedgerFixture.ledger(); let original = manual(ledger); ledger.entries = [original]
        let (data, preview) = try csv("日期,金额,收支,用途\n2026-11-20 10:00,32.00,支出,某某餐厅 午饭\n", into: ledger.accounts[0].id, of: ledger)
        let batch = try BillImporter.commit(preview, data: data, to: &ledger, now: now)
        let index = try XCTUnwrap(ledger.entries.firstIndex { $0.id == original.id })
        ledger.entries[index].purpose = "和同事午饭"
        BillImporter.undo(batchID: batch.id, in: &ledger, now: now)
        let restored = try XCTUnwrap(ledger.entries.first { $0.id == original.id })
        XCTAssertEqual(restored.purpose, "和同事午饭")
        var expected = original; expected.purpose = "和同事午饭"
        XCTAssertEqual(restored, expected)
        XCTAssertTrue(ledger.imports.isEmpty)
    }

    func testUndoKeepsOrganizerStepsInsideTheImport() throws {
        var ledger = FutureLedgerFixture.ledger(); let original = manual(ledger); ledger.entries = [original]
        let (data, preview) = try csv("日期,金额,收支,用途\n2026-11-20 10:00,32.00,支出,某某餐厅 午饭\n", into: ledger.accounts[0].id, of: ledger)
        let batch = try BillImporter.commit(preview, data: data, to: &ledger, now: now)
        // A later step of the same import changes the merged row: still the import's doing.
        let before = ledger
        let index = try XCTUnwrap(ledger.entries.firstIndex { $0.id == original.id })
        ledger.entries[index].note = "整理补充"
        ImportOrganization.recordUndo(batchID: batch.id, before: before, in: &ledger)
        BillImporter.undo(batchID: batch.id, in: &ledger, now: now)
        XCTAssertEqual(ledger.entries, [original])
    }

    // MARK: 3. Neutral wallet rows

    func testAlipayAndWeChatNeutralRowsAreNotDropped() throws {
        let ledger = FutureLedgerFixture.ledger()
        let alipay = """
        支付宝交易明细
        交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号,商家订单号,备注
        2026-11-01 10:00:00,投资理财,余额宝,,余额宝-自动转入,不计收支,100.00,账户余额,交易成功,A1,,
        2026-11-02 10:00:00,退款,某商家,,退款-衬衫,不计收支,20.00,账户余额,退款成功,A2,,
        2026-11-03 10:00:00,投资理财,余额宝,,余额宝-2026.11.02-收益发放,不计收支,0.50,余额宝,交易成功,A3,,
        2026-11-04 10:00:00,信用借还,花呗,,花呗主动还款-2026年11月账单,不计收支,300.00,账户余额,交易成功,A4,,

        """
        let (_, alipayPreview) = try csv(alipay, into: ledger.accounts[0].id, of: ledger, filename: "alipay.csv")
        XCTAssertEqual(alipayPreview.source, "支付宝")
        XCTAssertFalse(alipayPreview.rows.contains { $0.status == .invalid }, alipayPreview.rows.map(\.message).joined(separator: "；"))
        XCTAssertEqual(alipayPreview.rows.compactMap { $0.entry?.nature }, [.unknownOut, .refund, .income, .repayment])

        let wechat = """
        微信支付账单明细
        交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
        2026-11-05 10:00:00,转入零钱通-来自零钱,/,/,/,100.00,零钱,支付成功,W1,/,/
        2026-11-06 10:00:00,零钱通转出-到工商银行,/,/,/,50.00,零钱通,支付成功,W2,/,/

        """
        let (_, wechatPreview) = try csv(wechat, into: ledger.accounts[0].id, of: ledger, filename: "wechat.csv")
        XCTAssertEqual(wechatPreview.source, "微信")
        XCTAssertEqual(wechatPreview.rows.compactMap { $0.entry?.nature }, [.unknownOut, .unknownOut])
        // Wallet moves without a cash-tool word stay unknown flows, never spending or income.
        let moves = """
        交易时间,交易分类,交易对方,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号
        2026-11-08 10:00:00,投资理财,余额宝,单次转入,不计收支,1000.00,账户余额,交易成功,B1
        2026-11-09 10:00:00,其他,某银行,快速转出,不计收支,200.00,账户余额,交易成功,B2
        2026-11-10 10:00:00,其他,某平台,保证金退回,不计收支,50.00,账户余额,交易成功,B3

        """
        let (_, movePreview) = try csv(moves, into: ledger.accounts[0].id, of: ledger, filename: "alipay.csv")
        XCTAssertEqual(movePreview.rows.compactMap { $0.entry?.nature }, [.unknownOut, .unknownOut, .unknownIn])
        // Still unknowable: kept visible as invalid, never guessed.
        let (_, unclear) = try csv("交易时间,交易分类,交易对方,商品说明,收/支,金额,交易状态\n2026-11-07 10:00:00,其他,某人,,不计收支,1.00,交易成功\n", into: ledger.accounts[0].id, of: ledger, filename: "alipay.csv")
        XCTAssertEqual(unclear.rows.first?.status, .invalid)
    }

    // MARK: 5. Cross-source duplicates

    func testWalletThenBankStatementFlagsSameDayAndNextDaySameMerchant() throws {
        var ledger = FutureLedgerFixture.ledger()
        var wallet = FutureLedgerFixture.entry(ledger, date: "2026-11-19 12:30", amount: 2800, title: "午餐店 · 工作日午餐")
        wallet.source = "微信"; ledger.entries = [wallet]
        let account = ledger.accounts[0].id
        func status(_ line: String) throws -> ImportStatus? {
            try csv("日期,金额,收支,用途\n" + line + "\n", into: account, of: ledger, filename: "银行.csv").1.rows.first?.status
        }
        XCTAssertEqual(try status("2026-11-19,28.00,支出,财付通-某超市"), .possibleDuplicate)
        XCTAssertEqual(try status("2026-11-20,28.00,支出,财付通-午餐店"), .possibleDuplicate)
        XCTAssertEqual(try status("2026-11-20,28.00,支出,财付通-某超市"), .ready)
        XCTAssertEqual(try status("2026-11-21,28.00,支出,财付通-午餐店"), .ready)
        XCTAssertEqual(try status("2026-11-19,28.01,支出,财付通-午餐店"), .ready)
    }
}
