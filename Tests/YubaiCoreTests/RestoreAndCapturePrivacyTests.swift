import XCTest
@testable import YubaiCore

/// YHU-39: the recovery copy of an attachment is verified before it is kept, the weekly backup is always encrypted,
/// and a capture made with the ledger lock on says only its own amount and action.
final class RestoreAndCapturePrivacyTests: XCTestCase {
    private var parent: URL!

    override func setUpWithError() throws {
        parent = FileManager.default.temporaryDirectory.appendingPathComponent("yubai-yhu39-\(UUID())")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: parent) }

    // MARK: 3. Recovery/Payloads

    /// A ledger whose one bill keeps `data` as its screenshot (an attachment nothing refers to is not kept).
    private func ledger(with data: Data) -> (Ledger, Attachment) {
        var ledger = Ledger(); ledger.preferences.onboardingComplete = true
        let account = Account(name: "现金", at: Dates.parse("2026-12-01")!)
        let item = Attachment(name: "截图.png", data: data)
        var entry = Entry(date: Dates.parse("2026-12-02")!, amount: 100, accountID: account.id, title: "午饭")
        entry.attachmentID = item.id
        ledger.accounts = [account]; ledger.entries = [entry]; ledger.attachments = [item]
        return (ledger, item)
    }

    func testRecoveryNeverKeepsADamagedCopyOfAnAttachmentAndTakesAVerifiedOneLater() throws {
        let repository = LedgerRepository(directory: parent.appendingPathComponent("ledger"))
        let good = Data(repeating: 1, count: 512)
        var (ledger, item) = ledger(with: good)
        ledger = try repository.save(ledger, reason: "第一次")
        let original = repository.directory.appendingPathComponent("Attachments/" + item.id.uuidString)
        let shared = repository.directory.appendingPathComponent("Recovery/Payloads/" + item.id.uuidString)

        // The original goes bad without changing size: the snapshot taken before the next write must not copy it.
        try Data(repeating: 2, count: 512).write(to: original)
        ledger.updatedAt = ledger.updatedAt.addingTimeInterval(1)
        ledger = try repository.save(ledger, reason: "第二次")
        XCTAssertFalse(FileManager.default.fileExists(atPath: shared.path), "a damaged original is never installed as the shared recovery copy")
        let damaged = try XCTUnwrap(repository.recoveries().first)
        XCTAssertThrowsError(try repository.readRecovery(damaged), "that snapshot honestly counts as unreadable")

        // Once the original is whole again, the next snapshot keeps a verified copy every later one can trust.
        try good.write(to: original)
        ledger.updatedAt = ledger.updatedAt.addingTimeInterval(1)
        _ = try repository.save(ledger, reason: "第三次")
        XCTAssertEqual(try Data(contentsOf: shared), good)
        let latest = try XCTUnwrap(repository.recoveries().first)
        XCTAssertEqual(try repository.readRecovery(latest).attachments.map(\.id), [item.id])
    }

    func testADamagedSharedRecoveryCopyIsReplacedByAVerifiedOne() throws {
        let repository = LedgerRepository(directory: parent.appendingPathComponent("ledger"))
        let good = Data(repeating: 3, count: 256)
        var (ledger, item) = ledger(with: good)
        ledger = try repository.save(ledger, reason: "第一次")
        ledger.updatedAt = ledger.updatedAt.addingTimeInterval(1)
        ledger = try repository.save(ledger, reason: "第二次")
        let shared = repository.directory.appendingPathComponent("Recovery/Payloads/" + item.id.uuidString)
        XCTAssertEqual(try Data(contentsOf: shared), good)

        // A fresh repository (nothing cached) meets a shared copy damaged on disk.
        try Data(repeating: 9, count: 256).write(to: shared)
        let reopened = LedgerRepository(directory: repository.directory)
        var loaded = try reopened.load()
        loaded.updatedAt = loaded.updatedAt.addingTimeInterval(1)
        _ = try reopened.save(loaded, reason: "第三次")
        XCTAssertEqual(try Data(contentsOf: shared), good)
    }

    // MARK: 4. Weekly backup

    func testWeeklyBackupIsAlwaysEncryptedAndNeverPlain() throws {
        var ledger = Ledger(); ledger.preferences.onboardingComplete = true
        ledger.attachments = [Attachment(name: "原图.png", data: Data(repeating: 5, count: 64))]
        XCTAssertThrowsError(try Backup.exportEncrypted(ledger, password: ""), "no password, no backup")
        XCTAssertThrowsError(try Backup.exportEncrypted(ledger, password: "short"))
        let data = try Backup.exportEncrypted(ledger, password: "weekly-backup-1")
        let header = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(header["encrypted"] as? Bool, true)
        XCTAssertThrowsError(try Backup.restore(data), "the file opens only with the password")
        XCTAssertEqual(try Backup.restore(data, password: "weekly-backup-1").attachments.count, 1)
    }

    func testWeeklyBackupPasswordNeedsEightCharactersAndBelongsToItsLedger() throws {
        let storage = MemoryAPIKeyStorage()
        let password = AutoBackupPassword(ledgerID: UUID(), storage: storage)
        XCTAssertNil(try password.read())
        XCTAssertThrowsError(try password.save("1234567"))
        XCTAssertNil(try password.read())
        try password.save("12345678")
        XCTAssertEqual(try password.read(), "12345678")
        try storage.write("short")
        XCTAssertNil(try password.read(), "a stored value too short to encrypt with counts as none")
        try password.delete()
        XCTAssertNil(try password.read())

        #if !canImport(Security)
        // The default items are one per ledger and apart from the DeepSeek key (Linux keeps them in memory only;
        // Apple platforms are not tested here so no test ever touches a real Keychain).
        let first = UUID(), second = UUID()
        defer { try? AutoBackupPassword(ledgerID: first).delete(); try? AutoBackupPassword(ledgerID: second).delete() }
        try AutoBackupPassword(ledgerID: first).save("first-ledger-pw")
        XCTAssertNil(try AutoBackupPassword(ledgerID: second).read())
        XCTAssertEqual(try AutoBackupPassword(ledgerID: first).read(), "first-ledger-pw")
        XCTAssertNotEqual(try KeychainAPIKeyStorage().read(), "first-ledger-pw")
        #endif
    }

    // MARK: 6. What a capture says with the lock on

    private func capturedLedger(lock: Bool) throws -> (Ledger, Entry) {
        var ledger = Ledger()
        let account = Account(name: "招行储蓄卡", balance: 500_000, at: Dates.parse("2026-12-01")!)
        ledger.accounts = [account]; ledger.preferences.onboardingComplete = true
        ledger.preferences.lockEnabled = lock
        let result = try QuickCapture.applePay(merchant: "便利店", amount: "12.50", card: "招行", date: Dates.parse("2026-12-10")!, in: &ledger)
        return (ledger, result.entry)
    }

    func testLockedCaptureSaysOnlyItsAmountAndAction() throws {
        let (ledger, entry) = try capturedLedger(lock: true)
        XCTAssertNil(QuickCaptureNotice.ledgerSummary(ledger), "no 还能花 / 超支 / 这个月花了 while locked")
        let body = QuickCaptureNotice.notificationBody(entry: entry, ledger: ledger)
        XCTAssertEqual(body, "已记下 " + Money.text(entry.amount))
        for leak in ["还能花", "超支", "花了", "便利店", "招行储蓄卡"] { XCTAssertFalse(body.contains(leak), leak) }
    }

    func testUnlockedCaptureStillShowsTheBillAndTheLedgerLine() throws {
        let (ledger, entry) = try capturedLedger(lock: false)
        let summary = try XCTUnwrap(QuickCaptureNotice.ledgerSummary(ledger))
        let body = QuickCaptureNotice.notificationBody(entry: entry, ledger: ledger)
        XCTAssertTrue(body.contains("便利店"))
        XCTAssertTrue(body.contains(summary.title + " " + Money.text(summary.amount)))
    }
}
