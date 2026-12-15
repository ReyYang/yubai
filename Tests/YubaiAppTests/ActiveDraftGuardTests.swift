#if DEBUG
import XCTest
import YubaiCore
import YubaiDesignSystem
@testable import YubaiApp

/// `ActiveDraftGuard`: a shortcut while a draft page (固定收支, 拍小票, 导入's 拍小票) is open. A draft with changes
/// is asked about first, a clean one goes before the new surface opens, so nothing opens underneath a draft page or
/// replaces one unasked; every draft follows the same lock, expiry and ledger-switch rules, whichever page it is.
@MainActor
final class ActiveDraftGuardTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("yubai-draft-guard-tests-" + UUID().uuidString)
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

    /// A draft page opened on `host`, with or without changes.
    @discardableResult
    private func open(_ page: DraftPage, on host: DraftHost = .root, dirty: Bool, in store: AppStore) -> UUID {
        let id = store.navigation.openDraft(page, host: host)
        store.navigation.markDraft(id, dirty: dirty)
        return id
    }

    private func editor(_ store: AppStore) -> DraftPage { .fixedFlow(FixedFlowOpening(planID: nil, store: store)) }

    func testOpeningPushesTheDraftOnTheTab() throws {
        let store = try store()
        store.requestCapture(.fixedFlow(nil))
        let draft = try XCTUnwrap(store.navigation.drafts.last)
        guard case .draft(let route) = try XCTUnwrap(store.navigation.tabRouteRequest) else { return XCTFail("pushed as a page") }
        XCTAssertEqual(route.id, draft.id)
        XCTAssertEqual(draft.host, .root)
        guard case .fixedFlow(let opening) = route.page else { return XCTFail("固定收支 opens its editor") }
        XCTAssertNil(opening.planID)
        XCTAssertFalse(draft.dirty)
    }

    func testDirtyDraftHoldsTheShortcutUntilDiscarded() throws {
        let store = try store()
        let receipt = open(.receipt(nil), dirty: true, in: store)
        store.requestCapture(.receipt(Data([1])))
        XCTAssertEqual(store.navigation.drafts.map(\.id), [receipt], "a draft with changes is never replaced unasked")
        let token = try XCTUnwrap(store.navigation.captureAwaitingDiscard)
        XCTAssertEqual(token.owner, receipt)
        // 放弃改动: the draft goes at once and the shortcut is queued, then opens.
        XCTAssertTrue(store.navigation.leaveDraft(receipt, answering: token.id))
        XCTAssertTrue(store.navigation.drafts.isEmpty)
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        let next = try XCTUnwrap(store.navigation.queuedCapture)
        store.navigation.queuedCapture = nil
        store.requestCapture(next)
        let reopened = try XCTUnwrap(store.navigation.drafts.last)
        XCTAssertNotEqual(reopened.id, receipt)
        guard case .receipt(let photo) = reopened.route.page else { return XCTFail("拍小票 opens next") }
        XCTAssertEqual(photo, Data([1]))
    }

    func testCleanDraftClosesBeforeTheNewSurfaceOpens() throws {
        let store = try store()
        open(editor(store), dirty: false, in: store)
        store.requestCapture(.addEntry)
        XCTAssertTrue(store.navigation.drafts.isEmpty, "记一笔 must not open under the editor")
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        XCTAssertNotNil(store.entry.entrySheet)
    }

    func testEveryShortcutAsksWithItsOwnToken() throws {
        let store = try store()
        open(editor(store), dirty: true, in: store)
        store.requestCapture(.addEntry)
        let first = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        store.requestCapture(.ask(""))
        XCTAssertNotEqual(store.navigation.captureAwaitingDiscard?.id, first, "a second shortcut must raise the confirm again")
    }

    /// A late 继续编辑 or 放弃改动 answers its own shortcut only.
    func testConfirmButtonsAnswerTheirOwnToken() throws {
        let store = try store()
        let editor = open(editor(store), dirty: true, in: store)
        store.requestCapture(.addEntry)
        let a = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        store.requestCapture(.ask(""))
        let b = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        store.navigation.keepDraft(answering: a)
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.id, b)
        XCTAssertFalse(store.navigation.leaveDraft(editor, answering: a), "A was already answered")
        XCTAssertEqual(store.navigation.drafts.map(\.id), [editor], "a stale 放弃改动 keeps the draft for B's confirm")
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.id, b)
        XCTAssertNil(store.navigation.queuedCapture)
        XCTAssertTrue(store.navigation.leaveDraft(editor, answering: b))
        guard case .ask = try XCTUnwrap(store.navigation.queuedCapture) else { return XCTFail("B is the newest") }
    }

    func testShortcutGoesWithTheDraftThatHeldIt() throws {
        let store = try store()
        let receipt = open(.receipt(nil), dirty: true, in: store)
        store.requestCapture(.addEntry)
        let token = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        // The page went without 放弃改动 (popped, 去设置, its sheet closed).
        store.navigation.closeDraft(receipt)
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
        // A later, unrelated draft's 放弃改动 resumes nothing.
        let editor = open(editor(store), dirty: true, in: store)
        XCTAssertTrue(store.navigation.leaveDraft(editor, answering: token))
        XCTAssertNil(store.navigation.queuedCapture)
    }

    func testLockKeepsTheShortcutBoundToItsDraft() throws {
        let store = try store()
        let editor = open(editor(store), dirty: true, in: store)
        store.requestCapture(.addEntry)
        let before = try XCTUnwrap(store.navigation.captureAwaitingDiscard)
        store.lockForBackground()
        XCTAssertEqual(store.navigation.drafts.map(\.id), [editor], "the lock keeps the page and its changes")
        // Unlocked with the draft still there: it asks again, with a new token for the same draft.
        store.navigation.reissueCaptureAfterUnlock()
        let after = try XCTUnwrap(store.navigation.captureAwaitingDiscard)
        XCTAssertEqual(after.owner, editor); XCTAssertNotEqual(after.id, before.id)
        XCTAssertNil(store.navigation.queuedCapture, "never queued to open unasked")
        // The draft expired under the lock: the shortcut went with it.
        store.dropDraftsLeft(for: EntrySpec.draftLifetime)
        store.navigation.reissueCaptureAfterUnlock()
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
    }

    /// 放弃改动 accepted just before the lock: the shortcut waits for the unlock instead of opening behind it.
    func testShortcutAcceptedBeforeALockOpensAfterUnlocking() throws {
        let store = try store()
        let editor = open(editor(store), dirty: true, in: store)
        store.requestCapture(.addEntry)
        XCTAssertTrue(store.navigation.leaveDraft(editor, answering: store.navigation.captureAwaitingDiscard?.id))
        store.lockForBackground()
        guard case .addEntry = try XCTUnwrap(store.navigation.queuedCapture) else { return XCTFail("记一笔 waits for the unlock") }
        XCTAssertNil(store.entry.entrySheet)
        // A newer shortcut under the lock replaces it.
        store.requestCapture(.ask("x"))
        guard case .ask = try XCTUnwrap(store.navigation.queuedCapture) else { return XCTFail("the newest shortcut waits") }
    }

    /// The person's own back confirm, tapped just as a shortcut arrived: that shortcut opens after the draft goes.
    func testOwnDiscardCarriesAShortcutThatJustArrived() throws {
        let store = try store()
        let editor = open(editor(store), dirty: true, in: store)
        store.requestCapture(.addEntry)
        XCTAssertTrue(store.navigation.leaveDraft(editor, answering: nil))
        XCTAssertTrue(store.navigation.drafts.isEmpty)
        guard case .addEntry = try XCTUnwrap(store.navigation.queuedCapture) else { return XCTFail("记一笔 opens next") }
    }

    /// The top draft with changes is the one that asks, whichever page it is.
    func testTopDraftWithChangesAsks() throws {
        let store = try store()
        store.navigation.sheet = .imports
        let editor = open(editor(store), dirty: true, in: store)
        let imported = open(.receipt(Data([1])), on: ImportView.receiptHost, dirty: true, in: store)
        XCTAssertEqual(store.navigation.captureOwner(), imported)
        store.navigation.markDraft(imported, dirty: false)
        XCTAssertEqual(store.navigation.captureOwner(), editor)
        store.navigation.markDraft(editor, dirty: false)
        XCTAssertNil(store.navigation.captureOwner())
    }

    func testImportReceiptWithChangesAsksAndGoesWithImport() throws {
        let store = try store()
        store.navigation.sheet = .imports
        let receipt = open(.receipt(Data([1])), on: ImportView.receiptHost, dirty: true, in: store)
        XCTAssertNil(store.navigation.tabRouteRequest, "导入's 拍小票 is pushed inside 导入, not on the tab")
        XCTAssertEqual(store.navigation.draft(on: ImportView.receiptHost)?.id, receipt)
        store.requestCapture(.addEntry)
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.owner, receipt)
        // A lock keeps 导入, its receipt and the shortcut it held as they were.
        store.lockForBackground()
        XCTAssertEqual(store.navigation.draft(on: ImportView.receiptHost)?.id, receipt)
        XCTAssertEqual(store.navigation.captureAwaitingDiscard?.owner, receipt)
        // 导入 closing takes its receipt, and the shortcut it held, with it.
        store.navigation.sheet = nil
        XCTAssertTrue(store.navigation.drafts.isEmpty)
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
    }

    /// 问余白 over a clean import receipt: 导入 goes first, not left in front of the conversation.
    func testShortcutDismissesImportBeforeOpening() throws {
        let store = try store()
        store.navigation.sheet = .imports
        open(.receipt(Data([1])), on: ImportView.receiptHost, dirty: false, in: store)
        store.requestCapture(.ask("x"))
        XCTAssertNil(store.navigation.sheet)
        XCTAssertTrue(store.navigation.drafts.isEmpty)
        XCTAssertNotNil(store.ask.request)
    }

    func testRootDraftsLeaveWhenTheirPageIsPopped() throws {
        let store = try store()
        let editor = open(editor(store), dirty: true, in: store)
        let imported = open(.receipt(nil), on: ImportView.receiptHost, dirty: false, in: store)
        let shown = try XCTUnwrap(store.navigation.tabRouteRequest)
        store.navigation.closePoppedDrafts(from: [], to: [shown])
        XCTAssertEqual(store.navigation.drafts.map(\.id), [editor, imported])
        // 返回 or the edge swipe took it off the stack: only root pages are judged by the tab's stack.
        store.navigation.closePoppedDrafts(from: [.recurring, shown], to: [.recurring])
        XCTAssertEqual(store.navigation.drafts.map(\.id), [imported])
    }

    /// 放弃改动 on a page with changes, for a shortcut that opens another draft page: the old page coming off the
    /// stack must not take the new one with it, though the new one is registered before the stack shows it.
    func testDiscardingForAnotherDraftKeepsTheNewPage() throws {
        let store = try store()
        let first = open(editor(store), dirty: true, in: store)
        let firstRoute = try XCTUnwrap(store.navigation.tabRouteRequest)
        store.navigation.tabRouteRequest = nil
        store.requestCapture(.receipt(Data([1])))
        let token = try XCTUnwrap(store.navigation.captureAwaitingDiscard?.id)
        XCTAssertTrue(store.navigation.leaveDraft(first, answering: token))
        // What the queue opener does next frame.
        let queued = try XCTUnwrap(store.navigation.queuedCapture)
        store.navigation.queuedCapture = nil
        store.requestCapture(queued)
        let second = try XCTUnwrap(store.navigation.drafts.last?.id)
        XCTAssertNotEqual(second, first)
        // The stack lost the old page before it shows the new one; then it shows the new one.
        store.navigation.closePoppedDrafts(from: [firstRoute], to: [])
        XCTAssertEqual(store.navigation.drafts.map(\.id), [second], "the new page is not popped with the old one")
        let secondRoute = try XCTUnwrap(store.navigation.tabRouteRequest)
        store.navigation.closePoppedDrafts(from: [], to: [secondRoute])
        XCTAssertEqual(store.navigation.drafts.map(\.id), [second])
    }

    func testDraftIDsReadOnlyDraftRoutes() throws {
        let store = try store()
        let id = open(.receipt(nil), dirty: false, in: store)
        let route = try XCTUnwrap(store.navigation.tabRouteRequest)
        XCTAssertEqual(NavigationState.draftIDs(in: [.recurring, route, .aiSettings]), [id])
    }

    func testLedgerSwitchClearsDraftsAndTheirShortcut() throws {
        let store = try store()
        open(editor(store), dirty: true, in: store)
        open(.receipt(Data([1])), dirty: false, in: store)
        store.requestCapture(.addEntry)
        store.resetRootNavigation()
        XCTAssertTrue(store.navigation.drafts.isEmpty)
        XCTAssertNil(store.navigation.captureAwaitingDiscard)
    }

    func testDraftFlagsOnlyReachTheirOwnDraft() throws {
        let store = try store()
        let editor = open(editor(store), dirty: false, in: store)
        store.navigation.markDraft(UUID(), dirty: true)
        XCTAssertEqual(store.navigation.drafts.first?.dirty, false, "another draft's changes never mark this one")
        store.navigation.markDraft(editor, dirty: true)
        XCTAssertEqual(store.navigation.drafts.first?.dirty, true)
    }
}
#endif
