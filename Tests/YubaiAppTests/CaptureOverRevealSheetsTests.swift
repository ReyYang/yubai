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
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.owner, receipt.id)
        // 不保存: the shortcut is taken, the sheet closes, then the shortcut's sheet opens.
        let next = try XCTUnwrap(store.navigation.takeCapture(for: receipt.id))
        store.navigation.receipt = nil
        store.requestCaptureSheet(next)
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        XCTAssertNotNil(store.navigation.receipt)
        XCTAssertNotEqual(store.navigation.receipt?.id, receipt.id)
    }

    func testEveryShortcutAsksWithItsOwnToken() throws {
        let store = try store()
        var editor = FixedFlowEditorRequest(planID: nil); editor.dirty = true
        store.navigation.fixedFlowEditor = editor
        store.requestCaptureSheet(.addEntry)
        let first = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        store.requestCaptureSheet(.ask(""))
        XCTAssertNotEqual(store.navigation.captureAwaitingDiscard?.id, first, "a second shortcut must raise the confirm again")
    }

    func testShortcutGoesWithTheDraftThatHeldIt() throws {
        let store = try store()
        var receipt = ReceiptRequest(imageData: nil); receipt.dirty = true
        store.navigation.receipt = receipt
        store.requestCaptureSheet(.addEntry)
        // The ledger switched or the draft expired: the sheet went without 不保存.
        store.navigation.receipt = nil
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        // A later, unrelated draft's 不保存 resumes nothing.
        var editor = FixedFlowEditorRequest(planID: nil); editor.dirty = true
        store.navigation.fixedFlowEditor = editor
        XCTAssertNil(store.navigation.takeCapture(for: editor.id))
        // 继续改 drops it too.
        store.navigation.fixedFlowEditor = editor
        store.requestCaptureSheet(.addEntry)
        store.navigation.dropCapture(for: editor.id)
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
    }

    func testLockParksTheShortcutUntilUnlock() throws {
        let store = try store()
        var editor = FixedFlowEditorRequest(planID: nil); editor.dirty = true
        store.navigation.fixedFlowEditor = editor
        store.requestCaptureSheet(.addEntry)
        store.parkCaptureForUnlock()
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        guard case .addEntry = store.navigation.pendingQuickSheet else { return XCTFail("the shortcut waits for the unlock") }
        XCTAssertEqual(store.navigation.fixedFlowEditor?.id, editor.id, "the draft stays under the lock")
    }

    func testSavedDraftIsOnlyClosing() throws {
        let store = try store()
        var receipt = ReceiptRequest(imageData: nil); receipt.dirty = true; receipt.saved = true
        store.navigation.receipt = receipt
        store.requestCaptureSheet(.addEntry)
        XCTAssertNil(store.navigation.captureAwaitingDiscard, "a saved draft has nothing left to lose")
        XCTAssertNil(store.navigation.receipt)
        XCTAssertNotNil(store.entry.entrySheet)
    }

    func testImportReceiptWithChangesAsksToo() throws {
        let store = try store()
        store.navigation.sheet = .imports
        var receipt = ReceiptRequest(imageData: Data([1])); receipt.dirty = true
        store.navigation.importReceipt = receipt
        store.requestCaptureSheet(.addEntry)
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.owner, receipt.id)
        XCTAssertEqual(store.navigation.importReceipt?.id, receipt.id)
        // 导入 closing takes its receipt, and the shortcut it held, with it.
        store.navigation.sheet = nil
        XCTAssertNil(store.navigation.importReceipt)
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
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
