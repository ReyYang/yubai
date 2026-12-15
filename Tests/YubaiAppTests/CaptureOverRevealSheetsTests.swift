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

    private func dirtyReceipt() -> ReceiptRequest { var r = ReceiptRequest(imageData: nil); r.dirty = true; return r }
    private func dirtyEditor() -> FixedFlowEditorRequest { var r = FixedFlowEditorRequest(planID: nil); r.dirty = true; return r }

    func testDirtyReceiptHoldsTheShortcutUntilDiscarded() throws {
        let store = try store()
        let receipt = dirtyReceipt()
        store.navigation.receipt = receipt
        store.requestCaptureSheet(.screenshotReview(Data([1])))
        XCTAssertEqual(store.navigation.receipt?.id, receipt.id, "a draft with changes is never replaced unasked")
        let token = try XCTUnwrap(store.navigation.captureAwaitingDiscard)
        XCTAssertEqual(token.owner, receipt.id)
        // 不保存: leaving, then the shortcut is taken as the sheet closes, then it opens.
        XCTAssertTrue(store.navigation.leaveDraft(receipt.id, answering: token.id))
        let next = try XCTUnwrap(store.navigation.takeAfterLeave(receipt.id))
        store.navigation.receipt = nil
        store.requestCaptureSheet(next)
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

    func testEveryShortcutAsksWithItsOwnToken() throws {
        let store = try store()
        store.navigation.fixedFlowEditor = dirtyEditor()
        store.requestCaptureSheet(.addEntry)
        let first = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        store.requestCaptureSheet(.ask(""))
        XCTAssertNotEqual(store.navigation.captureAwaitingDiscard?.id, first, "a second shortcut must raise the confirm again")
    }

    /// 不保存 for A, then B before the close spring ends: B opens at once (the draft is leaving), A is not replayed.
    func testShortcutDuringTheCloseOpensAndTheOlderOneIsNotReplayed() throws {
        let store = try store()
        let receipt = dirtyReceipt()
        store.navigation.receipt = receipt
        store.requestCaptureSheet(.ask("A"))
        let a = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        XCTAssertTrue(store.navigation.leaveDraft(receipt.id, answering: a))
        store.requestCaptureSheet(.addEntry)                      // B
        XCTAssertNil(store.navigation.captureAwaitingDiscard, "a leaving draft does not hold B")
        XCTAssertNil(store.navigation.receipt)
        XCTAssertNotNil(store.entry.entrySheet)
        XCTAssertNil(store.navigation.takeAfterLeave(receipt.id), "the close spring's end replays nothing")
    }

    /// A late 继续改 or 不保存 answers its own shortcut only.
    func testConfirmButtonsAnswerTheirOwnToken() throws {
        let store = try store()
        let editor = dirtyEditor()
        store.navigation.fixedFlowEditor = editor
        store.requestCaptureSheet(.addEntry)
        let a = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        store.requestCaptureSheet(.ask(""))
        let b = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        store.navigation.dropCapture(a)
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.id, b)
        XCTAssertFalse(store.navigation.leaveDraft(editor.id, answering: a), "A was already answered")
        XCTAssertEqual(store.navigation.fixedFlowEditor?.leaving, false, "a stale 不保存 keeps the draft for B's confirm")
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.id, b)
        XCTAssertNil(store.navigation.takeAfterLeave(editor.id))
        XCTAssertTrue(store.navigation.leaveDraft(editor.id, answering: b))
        guard case .ask = try XCTUnwrap(store.navigation.takeAfterLeave(editor.id)) else { return XCTFail("B is the newest") }
    }

    func testShortcutGoesWithTheDraftThatHeldIt() throws {
        let store = try store()
        store.navigation.receipt = dirtyReceipt()
        store.requestCaptureSheet(.addEntry)
        let token = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        // The draft expired or the ledger switched: the sheet went without 不保存.
        store.navigation.receipt = nil
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        // A later, unrelated draft's 不保存 resumes nothing.
        store.navigation.fixedFlowEditor = dirtyEditor()
        XCTAssertTrue(store.navigation.leaveDraft(try XCTUnwrap(store.navigation.fixedFlowEditor?.id), answering: token))
        XCTAssertNil(store.navigation.captureAfterLeave)
    }

    func testLockKeepsTheShortcutBoundToItsDraft() throws {
        let store = try store()
        let editor = dirtyEditor()
        store.navigation.fixedFlowEditor = editor
        store.requestCaptureSheet(.addEntry)
        let before = try XCTUnwrap(store.navigation.captureAwaitingDiscard)
        // Unlocked with the draft still there: it asks again, with a new token for the same draft.
        store.navigation.reissueCaptureAfterUnlock()
        let after = try XCTUnwrap(store.navigation.captureAwaitingDiscard)
        XCTAssertEqual(after.owner, editor.id); XCTAssertNotEqual(after.id, before.id)
        XCTAssertNil(store.navigation.pendingQuickSheet, "never queued to open unasked")
        // The draft expired under the lock: the shortcut went with it.
        store.navigation.fixedFlowEditor = nil
        store.navigation.reissueCaptureAfterUnlock()
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
    }

    /// 不保存 accepted, then the app locks before the close spring ends: the lock removes the leaving draft (固定收支,
    /// 拍小票, or 导入's 拍小票, with 导入 itself kept open under the lock), and the shortcut waits for the unlock
    /// instead of going with it.
    func testShortcutAcceptedBeforeALockOpensAfterUnlocking() throws {
        let store = try store()
        let editor = dirtyEditor(), receipt = dirtyReceipt()
        var imported = ReceiptRequest(imageData: Data([1])); imported.dirty = true
        let drafts: [(UUID, (NavigationState) -> Void)] = [
            (editor.id, { $0.fixedFlowEditor = editor }),
            (receipt.id, { $0.receipt = receipt }),
            (imported.id, { $0.sheet = .imports; $0.importReceipt = imported }),
        ]
        for (id, open) in drafts {
            store.navigation.clearRevealDrafts(); store.navigation.sheet = nil; store.navigation.pendingQuickSheet = nil
            store.ledger.locked = false
            open(store.navigation)
            store.requestCaptureSheet(.addEntry)
            let token = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
            XCTAssertTrue(store.navigation.leaveDraft(id, answering: token))
            let sheet = store.navigation.sheet?.id
            store.lockForBackground()
            XCTAssertNil(store.navigation.fixedFlowEditor); XCTAssertNil(store.navigation.receipt); XCTAssertNil(store.navigation.importReceipt)
            XCTAssertEqual(store.navigation.sheet?.id, sheet, "the lock leaves 导入 open underneath")
            guard case .addEntry = try XCTUnwrap(store.navigation.pendingQuickSheet) else { return XCTFail("记一笔 waits for the unlock") }
            XCTAssertNil(store.navigation.takeAfterLeave(id), "the close spring's end opens nothing twice")
        }
        // A draft still being edited stays under the lock.
        let open = dirtyEditor()
        store.navigation.pendingQuickSheet = nil
        store.navigation.fixedFlowEditor = open
        store.lockForBackground()
        XCTAssertEqual(store.navigation.fixedFlowEditor?.id, open.id)
        XCTAssertNil(store.navigation.pendingQuickSheet)
    }

    /// 导入 dismissed while its 拍小票 is closing after 不保存: the shortcut is handed on, not lost.
    func testDismissingImportMidCloseHandsTheShortcutOn() throws {
        let store = try store()
        store.navigation.sheet = .imports
        var receipt = ReceiptRequest(imageData: Data([1])); receipt.dirty = true
        store.navigation.importReceipt = receipt
        store.requestCaptureSheet(.ask("x"))
        XCTAssertTrue(store.navigation.leaveDraft(receipt.id, answering: store.navigation.captureAwaitingDiscard?.id))
        store.navigation.sheet = nil
        XCTAssertNil(store.navigation.captureAfterLeave, "nothing stale is left behind")
        guard case .ask = try XCTUnwrap(store.navigation.pendingQuickSheet) else { return XCTFail("the shortcut opens next") }
    }

    /// The person's own close confirm, tapped just as a shortcut arrived: that shortcut opens after the draft goes.
    func testOwnCloseDiscardCarriesAShortcutThatJustArrived() throws {
        let store = try store()
        let editor = dirtyEditor()
        store.navigation.fixedFlowEditor = editor
        store.requestCaptureSheet(.addEntry)
        XCTAssertTrue(store.navigation.leaveDraft(editor.id, answering: nil))
        XCTAssertEqual(store.navigation.fixedFlowEditor?.leaving, true)
        guard case .addEntry = try XCTUnwrap(store.navigation.takeAfterLeave(editor.id)) else { return XCTFail("记一笔 opens next") }
    }

    /// A newer shortcut wins over one waiting for its discarded draft to finish closing.
    func testNewerShortcutReplacesOneWaitingOnTheClose() throws {
        let store = try store()
        let editor = dirtyEditor()
        store.navigation.fixedFlowEditor = editor
        store.requestCaptureSheet(.addEntry)
        XCTAssertTrue(store.navigation.leaveDraft(editor.id, answering: store.navigation.captureAwaitingDiscard?.id))
        store.ledger.locked = true
        store.requestCaptureSheet(.ask("x"))
        guard case .ask = try XCTUnwrap(store.navigation.pendingQuickSheet) else { return XCTFail("the newest shortcut waits") }
        XCTAssertNil(store.navigation.takeAfterLeave(editor.id))
    }

    func testSavedDraftIsOnlyClosing() throws {
        let store = try store()
        var receipt = dirtyReceipt(); receipt.saved = true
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
        // A lock keeps 导入, its receipt and the shortcut it held as they were.
        store.lockForBackground()
        XCTAssertEqual(store.navigation.importReceipt?.id, receipt.id)
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.owner, receipt.id)
        // 导入 closing takes its receipt, and the shortcut it held, with it.
        store.navigation.sheet = nil
        XCTAssertNil(store.navigation.importReceipt)
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
    }

    /// 问余白 over a clean import receipt: 导入 goes first, not left in front of the conversation.
    func testShortcutDismissesImportBeforeOpening() throws {
        let store = try store()
        store.navigation.sheet = .imports
        store.navigation.importReceipt = ReceiptRequest(imageData: Data([1]))
        store.requestCaptureSheet(.ask("x"))
        XCTAssertNil(store.navigation.sheet)
        XCTAssertNil(store.navigation.importReceipt)
        XCTAssertNotNil(store.ask.request)
    }

    func testLedgerSwitchClearsDraftsAndTheirShortcut() throws {
        let store = try store()
        store.navigation.fixedFlowEditor = dirtyEditor()
        store.navigation.receipt = ReceiptRequest(imageData: Data([1]))
        store.requestCaptureSheet(.addEntry)
        store.resetRootNavigation()
        XCTAssertNil(store.navigation.fixedFlowEditor); XCTAssertNil(store.navigation.receipt)
        XCTAssertNil(store.navigation.importReceipt); XCTAssertNil(store.navigation.captureAwaitingDiscard)
    }

    func testDraftFlagsOnlyReachTheirOwnRequest() throws {
        let store = try store()
        let editor = FixedFlowEditorRequest(planID: nil)
        store.navigation.fixedFlowEditor = editor
        store.navigation.updateDraft(UUID(), saved: true)
        XCTAssertEqual(store.navigation.fixedFlowEditor?.saved, false, "another request's save never marks this one")
        store.navigation.updateDraft(editor.id, saved: true)
        XCTAssertEqual(store.navigation.fixedFlowEditor?.saved, true)
    }
}
#endif
