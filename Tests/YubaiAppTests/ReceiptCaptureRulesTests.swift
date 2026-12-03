#if DEBUG
import XCTest
import YubaiCore
@testable import YubaiApp

/// 拍小票: failures sorted by type into what fixes them, and 记完还能花 from the save it previews.
final class ReceiptCaptureRulesTests: XCTestCase {
    private let now = Dates.parse("2026-11-20 12:00")!

    func testFailuresAreSortedByTypeNotMessage() {
        XCTAssertEqual(ReceiptCapturePage.classify(ReceiptReadError.noAmounts), .photo("没认出金额"))
        XCTAssertEqual(ReceiptCapturePage.classify(ReceiptReadError.mismatch), .photo("金额对不上原图"))
        // 401 / 403: retrying cannot help, the key settings can.
        XCTAssertEqual(ReceiptCapturePage.classify(DeepSeekError.unauthorized), .setup("AI 密钥用不了"))
        XCTAssertEqual(ReceiptCapturePage.classify(DeepSeekError.modelUnavailable("x")), .setup("模型用不了"))
        XCTAssertEqual(ReceiptCapturePage.classify(DeepSeekError.network), .request("没连上 AI"))
        // A message that happens to read like the photo's is still the request's.
        XCTAssertEqual(ReceiptCapturePage.classify(YubaiError.invalid("没认出金额")), .request("没连上 AI"))
    }

    private func ledger(balance: Int64, at date: Date) -> Ledger {
        var value = Ledger()
        value.accounts = [Account(name: "Bank", balance: balance, at: date)]
        return value
    }

    private func draft(_ amount: Int64, in value: Ledger) -> EntryDraft {
        EntryDraft(date: now, amount: amount, amountConfirmed: true, accountID: value.accounts[0].id, title: "便利店", category: "餐饮")
    }

    func testAvailableAfterKeepsItsSignWhenOverspent() throws {
        let value = ledger(balance: 10_000, at: Dates.parse("2026-11-01")!)
        let after = try ReceiptCapturePage.availableAfter([draft(25_000, in: value)], in: value, now: now)
        var saved = value
        try QuickCapture.record([draft(25_000, in: value)], in: &saved, source: "截图记", withoutOpeningApp: false, now: now)
        XCTAssertEqual(after, Finance.spendableBreakdown(saved, now: now).rawR)
        XCTAssertLessThan(try XCTUnwrap(after), 0)
    }

    func testAvailableAfterIsUnknownWithoutAStartingBalance() throws {
        // FirstUse's placeholder anchor: no balance was ever entered.
        let value = ledger(balance: 0, at: Date(timeIntervalSince1970: -2_208_988_800))
        XCTAssertNil(try ReceiptCapturePage.availableAfter([draft(2_000, in: value)], in: value, now: now))
    }

    /// A receipt that pays a bill due today: saving links it to the bill (`AppStore.followUp`), so the preview must
    /// too, or it counts the money twice and shows an overspend.
    func testAvailableAfterCountsTheBillTheReceiptSettles() throws {
        var value = ledger(balance: 10_000, at: Dates.parse("2026-11-01")!)
        var bill = Plan(title: "电费", amount: 7_000, dueDate: Dates.day(now), frequency: .monthly, category: "居住")
        bill.accountID = value.accounts[0].id
        value.plans = [bill]
        let receipt = EntryDraft(date: now, amount: 7_000, amountConfirmed: true, accountID: value.accounts[0].id, title: "电费", category: "居住")
        let after = try XCTUnwrap(try ReceiptCapturePage.availableAfter([receipt], in: value, now: now))
        var saved = value
        try QuickCapture.record([receipt], in: &saved, source: "截图记", withoutOpeningApp: false, now: now)
        let unlinked = Finance.spendableBreakdown(saved, now: now).rawR
        AppStore.followUp(&saved, after: value, now: now)
        XCTAssertEqual(after, Finance.spendableBreakdown(saved, now: now).rawR)
        XCTAssertGreaterThan(after, unlinked)
    }

    func testUnavailableAIOutranksAnOlderRetryableFailure() {
        XCTAssertEqual(ReceiptCapturePage.banner(unavailable: "模型用不了", failure: .request("没连上 AI")), .setup("模型用不了"))
        XCTAssertEqual(ReceiptCapturePage.banner(unavailable: nil, failure: .request("没连上 AI")), .request("没连上 AI"))
        XCTAssertNil(ReceiptCapturePage.banner(unavailable: nil, failure: nil))
    }
}
#endif
