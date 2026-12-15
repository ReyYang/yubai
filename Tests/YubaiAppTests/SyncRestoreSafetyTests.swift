#if DEBUG
import XCTest
import YubaiCore
import YubaiDesignSystem
@testable import YubaiApp

/// YHU-39: restores go through one pipeline (marked for upload, adopted only once on disk, locked again after an
/// unreadable ledger), a sync choice never drops what was recorded meanwhile, and a shortcut says 已记下 only once
/// the bill is on disk. Each test writes into its own temporary folder.
@MainActor
final class SyncRestoreSafetyTests: XCTestCase {
    private var directory: URL!
    private var locationKey: String { "ledgerLocation:" + directory.path }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("yubai-yhu39-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: locationKey)
        try? FileManager.default.removeItem(at: directory)
    }

    private func ledger(named name: String, lock: Bool = false) throws -> Ledger {
        var ledger = Ledger()
        ledger.accounts = [Account(name: name, balance: 100_000, at: Dates.parse("2026-12-01")!)]
        ledger.preferences.onboardingComplete = true
        ledger.preferences.lockEnabled = lock
        try ledger.validate()
        return ledger
    }

    private func store() throws -> AppStore { AppStore(testing: try ledger(named: "Bank"), directory: directory) }

    // MARK: 1 · one restore pipeline

    func testBackupRestoredOverAnUnreadableICloudLedgerIsMarkedForUpload() async throws {
        let store = try store()
        UserDefaults.standard.set(LedgerLocation.iCloud.rawValue, forKey: locationKey)
        store.ledger.loadFailure = "账本文件损坏"
        let backup = try ledger(named: "从备份恢复")

        let outcome = await store.restoreBackup(backup)

        XCTAssertEqual(outcome, .restored)
        XCTAssertNil(store.ledger.loadFailure)
        XCTAssertEqual(store.ledger.current.accounts.map(\.name), ["从备份恢复"])
        XCTAssertEqual(try store.sync.localRepository.load().accounts.map(\.name), ["从备份恢复"], "adopted only once on disk")
        XCTAssertTrue(store.sync.localRepository.hasPendingSync, "the cloud's older copy cannot come back over it")
        XCTAssertEqual(store.sync.pendingUpload?.id, backup.id)
        XCTAssertEqual(store.navigation.toast, "账本已恢复，原账本已保留")
    }

    func testBackupRestoredOverALocalLedgerIsNotMarkedForUpload() async throws {
        let store = try store()
        let outcome = await store.restoreBackup(try ledger(named: "从备份恢复"))
        XCTAssertEqual(outcome, .restored)
        XCTAssertFalse(store.sync.localRepository.hasPendingSync)
        XCTAssertNil(store.sync.pendingUpload)
    }

    // MARK: 5 · the lock after an unreadable ledger

    func testRestoreAfterAnUnreadableLedgerLocksTheRestoredLedger() async throws {
        let store = try store()
        store.ledger.loadFailure = "账本文件损坏"
        XCTAssertFalse(store.ledger.locked, "an unreadable ledger was never locked at launch")

        let outcome = await store.restoreBackup(try ledger(named: "上了锁的账本", lock: true))

        XCTAssertEqual(outcome, .restored)
        XCTAssertEqual(store.ledger.locked, store.lockActive)
        XCTAssertEqual(store.ledger.locked, AppStore.devicePasscodeSet, "locked whenever the phone can unlock it")
    }

    func testRestoreFromSettingsDoesNotLockAnOpenLedger() async throws {
        let store = try store()
        let outcome = await store.restoreBackup(try ledger(named: "上了锁的账本", lock: true))
        XCTAssertEqual(outcome, .restored)
        XCTAssertFalse(store.ledger.locked, "the person already unlocked this session")
    }

    // MARK: 2 · a sync choice keeps what was recorded meanwhile

    func testChoosingAVersionAfterANewBillOffersThisDevicesCopyAgain() async throws {
        let store = try store()
        let cloud = try ledger(named: "云端")
        let source = FileLedgerVersionSource(repository: LedgerRepository(directory: directory.appendingPathComponent("cloud")))
        let choice = SyncChoice(versions: [LedgerVersion(id: "cloud", ledger: cloud)], source: source, target: .local,
                                switching: false, revision: store.ledger.ledgerRevision)
        // A bill recorded after the versions were put together (as a shortcut does while iCloud is read).
        XCTAssertTrue(store.update("记一笔", entryMotion: false, showToast: false) { ledger in
            ledger.entries.append(Entry(date: Dates.parse("2026-12-10")!, amount: 1_250, accountID: ledger.accounts[0].id, title: "便利店"))
        })
        let recorded = try XCTUnwrap(store.ledger.current.entries.first?.id)
        store.sync.syncChoice = choice

        await store.chooseSyncVersion(choice, id: "cloud")

        XCTAssertTrue(store.ledger.current.entries.contains { $0.id == recorded }, "nothing was resolved over the new bill")
        let refreshed = try XCTUnwrap(store.sync.syncChoice)
        XCTAssertEqual(refreshed.versions.first?.id, "device")
        XCTAssertTrue(refreshed.versions.first?.ledger.entries.contains { $0.id == recorded } == true)
        XCTAssertFalse(refreshed.versions.first?.ledger.preferences.lockEnabled ?? true)
        XCTAssertEqual(refreshed.revision, store.ledger.ledgerRevision)
        XCTAssertNotNil(store.navigation.error)
    }

    // MARK: 3 · 已记下 only once on disk

    func testShortcutCaptureReturnsOnlyOnceTheBillIsOnDisk() async throws {
        let store = try store()
        let result = try await store.captureUpdate("Apple Pay 记一笔") {
            try QuickCapture.applePay(merchant: "便利店", amount: "12.50", card: "招行", date: Dates.parse("2026-12-10")!, in: &$0)
        }
        XCTAssertTrue(store.ledger.persistenceTasks.isEmpty)
        XCTAssertTrue(try LedgerRepository(directory: directory).load().entries.contains { $0.id == result.entry.id })
    }

    func testShortcutCaptureThatCannotBeWrittenIsNotReportedAsSaved() async throws {
        let store = try store()
        // A first write puts the ledger on disk; then the next one cannot keep its 恢复前 snapshot (a file stands
        // where the recovery folder goes), so the write fails. Folder permissions would not do: the repository
        // sets its own folder back to 0700 before writing.
        _ = try await store.captureUpdate("记一笔") { $0.preferences.onboardingComplete = true }
        try Data("x".utf8).write(to: directory.appendingPathComponent("Recovery"))
        do {
            _ = try await store.captureUpdate("Apple Pay 记一笔") {
                try QuickCapture.applePay(merchant: "便利店", amount: "12.50", card: "招行", date: Dates.parse("2026-12-10")!, in: &$0)
            }
            XCTFail("a failed write must not answer 已记下")
        } catch {}
        if store.ledger.loadFailure == nil {
            XCTAssertTrue(store.ledger.current.activeEntries.isEmpty, "the app went back to the disk's copy")
        }
    }
}
#endif
