#if DEBUG
import XCTest
import YubaiCore
@testable import YubaiApp

/// A shortcut's sheet while 固定收支 or 拍小票 is open: a draft with changes is asked about first, a clean one
/// goes before the new sheet opens, so nothing opens underneath them or replaces a draft unasked.
@MainActor
final class CaptureOverRevealSheetsTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("yubai-capture-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: directory) }

    private func store() throws -> AppStore {
        var ledger = Ledger()
        ledger.accounts = [Account(name: "Bank", balance: 100_000, at: Dates.parse("2026-11-01")!)]
        ledger.preferences.onboardingComplete = true
        try ledger.validate()
        return AppStore(testing: ledger, directory: directory)
    }

    func testDirtyReceiptHoldsTheShortcutUntilDiscarded() throws {
        let store = try store()
        var receipt = ReceiptRequest(imageData: nil); receipt.dirty = true
        store.navigation.receipt = receipt
        store.requestCaptureSheet(.screenshotReview(Data([1])))
        XCTAssertEqual(store.navigation.receipt?.id, receipt.id, "a draft with changes is never replaced unasked")
        XCTAssertNotNil(store.navigation.captureAwaitingDiscard)
        // 不保存: the sheet closes, then the shortcut's sheet opens.
        store.navigation.receipt = nil
        store.resumeCaptureAfterDiscard()
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        XCTAssertNotNil(store.navigation.receipt)
        XCTAssertNotEqual(store.navigation.receipt?.id, receipt.id)
    }

    func testCleanEditorClosesBeforeTheNewSheetOpens() throws {
        let store = try store()
        store.navigation.fixedFlowEditor = FixedFlowEditorRequest(planID: nil)
        store.requestCaptureSheet(.addEntry)
        XCTAssertNil(store.navigation.fixedFlowEditor, "记一笔 must not open under the editor")
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        XCTAssertNotNil(store.entry.entrySheet)
    }
}
#endif
