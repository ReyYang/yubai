#if DEBUG
import XCTest
import YubaiCore
import YubaiDesignSystem
@testable import YubaiApp

/// YHU-31: the lock covers the app from its own window and takes nothing down. Whatever was open when the app
/// went to the background (system sheets, the bill card, overview and settings sheets, 问余白, unsaved drafts) is
/// there after unlocking; only what had already been saved or discarded goes, and drafts left too long expire.
@MainActor
final class LockKeepsPagesTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("yubai-lock-tests-" + UUID().uuidString)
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

    /// A draft page with changes, as `ActiveDraftGuard` holds it.
    @discardableResult
    private func dirtyDraft(_ page: DraftPage, on host: DraftHost = .root, in store: AppStore) -> UUID {
        let id = store.navigation.openDraft(page, host: host)
        store.navigation.markDraft(id, dirty: true)
        return id
    }

    func testLockKeepsEverySurfaceThatWasOpen() throws {
        let store = try store()
        let ask = AskRequest(text: "这个月吃饭花了多少")
        let restore = VersionRestoreState(recovery: Recovery(url: directory.appendingPathComponent("v1"), date: .now, name: "v1"),
                                          failure: "没恢复成功")
        let card = UUID()
        store.navigation.sheet = .backup
        store.navigation.billCardID = card
        store.overview.reviewPeriodSheet = .previous
        store.navigation.settingsSheet = .appearance
        store.ask.request = ask
        store.navigation.versionRestore = restore
        store.navigation.toast = "已删除 · 午饭 28.00"
        store.navigation.warning = WarningBar(message: "存储空间不足")

        store.lockForBackground()

        XCTAssertTrue(store.ledger.locked)
        XCTAssertEqual(store.navigation.sheet?.id, AppSheet.backup.id, "a system sheet stays under the lock")
        XCTAssertEqual(store.navigation.billCardID, card)
        XCTAssertEqual(store.overview.reviewPeriodSheet, .previous)
        XCTAssertEqual(store.navigation.settingsSheet, .appearance)
        XCTAssertEqual(store.ask.request, ask, "问余白 stays open; only its request in flight stops")
        XCTAssertFalse(store.ask.busy)
        XCTAssertEqual(store.navigation.versionRestore?.recovery.id, restore.recovery.id)
        XCTAssertEqual(store.navigation.versionRestore?.failure, "没恢复成功", "a failed restore keeps its 再试一次")
        // The lock screen shows nothing about the ledger: the toast and an earlier amber bar go.
        XCTAssertNil(store.navigation.toast)
        XCTAssertNil(store.navigation.warning)
    }

    func testLockKeepsUnsavedDraftsAndDropsOnlyClosingOnes() throws {
        let store = try store()
        store.requestCapture(.addEntry)
        let entry = try XCTUnwrap(store.entry.entrySheet)
        let editor = dirtyDraft(.fixedFlow(FixedFlowOpening(planID: nil, store: store)), in: store)
        let receipt = dirtyDraft(.receipt(nil), in: store)

        store.lockForBackground()

        XCTAssertEqual(store.entry.entrySheet?.id, entry.id, "an open 记一笔 waits under the lock with its draft")
        XCTAssertEqual(store.navigation.drafts.map(\.id), [editor, receipt], "draft pages stay under the lock")

        // Already leaving: only animating away, so the lock takes it now.
        store.ledger.locked = false
        store.entry.entrySheet?.leaving = true
        store.lockForBackground()
        XCTAssertNil(store.entry.entrySheet)
    }

    func testImportStaysWithItsReceiptUnderTheLock() throws {
        let store = try store()
        store.navigation.sheet = .imports
        let receipt = dirtyDraft(.receipt(Data([1])), on: ImportView.receiptHost, in: store)
        store.lockForBackground()
        XCTAssertEqual(store.navigation.draft(on: ImportView.receiptHost)?.id, receipt)
        XCTAssertEqual(store.navigation.sheet?.id, AppSheet.imports.id)
    }

    /// YHU-31 review: every registered draft expires with 记一笔's, 导入's 拍小票 included (导入 itself stays open
    /// under the lock, so it no longer takes its receipt away).
    func testDraftsExpireOnlyAfterTheirLifetime() throws {
        let store = try store()
        store.requestCapture(.addEntry)
        dirtyDraft(.fixedFlow(FixedFlowOpening(planID: nil, store: store)), in: store)
        dirtyDraft(.receipt(nil), in: store)
        store.navigation.sheet = .imports
        dirtyDraft(.receipt(Data([1])), on: ImportView.receiptHost, in: store)
        store.lockForBackground()

        store.dropDraftsLeft(for: EntrySpec.draftLifetime - .seconds(1))
        XCTAssertNotNil(store.entry.entrySheet)
        XCTAssertEqual(store.navigation.drafts.count, 3)

        store.dropDraftsLeft(for: EntrySpec.draftLifetime)
        XCTAssertNil(store.entry.entrySheet)
        XCTAssertNil(store.entry.retainedEntryDraft)
        XCTAssertTrue(store.navigation.drafts.isEmpty, "导入's 拍小票 expires with the rest")
        XCTAssertEqual(store.navigation.sheet?.id, AppSheet.imports.id, "导入 itself holds no draft and stays")
    }

    func testShortcutUnderTheLockWaitsForTheUnlock() throws {
        let store = try store()
        store.navigation.sheet = .backup
        store.lockForBackground()
        store.requestCapture(.addEntry)
        XCTAssertNil(store.entry.entrySheet, "nothing opens behind the lock")
        guard case .addEntry = try XCTUnwrap(store.navigation.queuedCapture) else { return XCTFail("记一笔 waits for the unlock") }
        XCTAssertEqual(store.navigation.sheet?.id, AppSheet.backup.id)
    }
}
#endif
