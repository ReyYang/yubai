#if DEBUG
import XCTest
import YubaiCore
@testable import YubaiApp

/// 问余白审批卡确认后的真实反馈：`applyReporting` 交回跳过项，`AskController` 记住结果直到对话重置。
@MainActor
final class AskApplyReportingTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("yubai-ask-apply-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testApplyReportingReturnsSkippedItemsAndOutcomeLastsUntilReset() throws {
        let start = Dates.parse("2026-11-01")!
        var ledger = Ledger()
        let bank = Account(name: "招行", kind: .bank, balance: 1_000_000, at: start)
        ledger.accounts = [bank]
        ledger.preferences.onboardingComplete = true
        let lunch = Entry(date: Dates.parse("2026-11-02 12:00")!, amount: 3_000, accountID: bank.id, title: "午饭", category: Classification.pendingCategory)
        var removed = Entry(date: Dates.parse("2026-11-02 19:00")!, amount: 4_000, accountID: bank.id, title: "晚饭", category: Classification.pendingCategory)
        removed.deletedAt = Dates.parse("2026-11-03")!
        ledger.entries = [lunch, removed]
        try ledger.validate()
        let store = AppStore(testing: ledger, directory: directory)

        var change = ChangeSet(source: "问余白", reason: "整理用途", items: [
            .setPurpose(entry: lunch.id, text: "工作餐"), .setPurpose(entry: removed.id, text: "聚餐")])
        change.createdAt = Dates.parse("2026-11-04")!
        let skipped = try XCTUnwrap(store.applyReporting(change, label: "问余白修改", silently: true))
        XCTAssertEqual(skipped.count, 1)
        XCTAssertTrue(skipped[0].contains("记录已删除或找不到"), skipped[0])
        XCTAssertEqual(store.ledger.current.entries.first { $0.id == lunch.id }?.purpose, "工作餐")

        let outcome = AskApplyOutcome(total: change.items.count, skipped: skipped)
        XCTAssertEqual(outcome.summary(done: "已改好"), "改好 1 项，跳过 1 项")
        store.ask.record(outcome, for: change.id)
        XCTAssertEqual(store.ask.outcomes[change.id], outcome)
        store.ask.reset()
        XCTAssertTrue(store.ask.outcomes.isEmpty)
    }
}
#endif
