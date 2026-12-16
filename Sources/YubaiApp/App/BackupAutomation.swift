import Foundation
import YubaiCore
import YubaiDesignSystem

/// Folder access belongs to this device, never to the portable ledger or its backups.
@MainActor final class WeeklyBackupAccess {
    static let shared = WeeklyBackupAccess()
    private var task: Task<Void, Never>?
    /// Ledgers already told this launch that the weekly backup has no password: once, not on every return.
    private var remindedWithoutPassword: Set<UUID> = []
    nonisolated private static func key(_ ledgerID: UUID) -> String { "Yubai.weeklyBackupFolder." + ledgerID.uuidString }

    func hasFolder(for ledgerID: UUID) -> Bool { UserDefaults.standard.data(forKey: Self.key(ledgerID)) != nil }

    func remember(_ folder: URL, for ledgerID: UUID) async throws {
        try await Task.detached(priority: .utility) { try Self.rememberFolder(folder, for: ledgerID) }.value
    }
    nonisolated static func rememberFolder(_ folder: URL, for ledgerID: UUID) throws {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let options: URL.BookmarkCreationOptions = .minimalBookmark
        let bookmark = try folder.bookmarkData(options: options, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: Self.key(ledgerID))
    }

    func start(in store: AppStore) {
        let now = Dates.now
        guard task == nil, !store.ledger.locked, store.ledger.loadFailure == nil,
              !store.sync.syncBusy, store.sync.syncChoice == nil, !store.sync.switchingLedgerLocation, !store.sync.choosingSyncVersion,
              LedgerBackup.isAutoBackupDue(store.ledger.preferences, now: now),
              let bookmark = UserDefaults.standard.data(forKey: Self.key(store.ledger.current.id)) else { return }
        task = Task { @MainActor [weak self, weak store] in
            defer { self?.task = nil }
            guard let self, let store else { return }
            let ledgerID = store.ledger.current.id
            await store.flushPersistence()
            guard !Task.isCancelled, store.ledger.current.id == ledgerID, !store.ledger.locked,
                  LedgerBackup.isAutoBackupDue(store.ledger.preferences, now: now) else { return }
            let ledger = store.ledger.current
            do {
                // Encrypted with the person's own weekly backup password, or not written at all: never a plain file.
                let password = try await Self.password(for: ledgerID)
                guard let password else {
                    if !self.remindedWithoutPassword.contains(ledgerID) {
                        self.remindedWithoutPassword.insert(ledgerID)
                        store.navigation.warning = WarningBar(message: "每周自动备份还没设密码，这次没有备份", action: .backupPassword)
                    }
                    return
                }
                let refreshedBookmark = try await Task.detached(priority: .utility) {
                    try Self.write(ledger, password: password, bookmark: bookmark, at: now)
                }.value
                if let refreshedBookmark { UserDefaults.standard.set(refreshedBookmark, forKey: Self.key(ledgerID)) }
                store.recordSuccessfulBackup(of: ledgerID, at: now)
            } catch { if store.ledger.current.id == ledgerID { store.navigation.error = error.localizedDescription } }
        }
    }

    /// Keychain reads are synchronous IPC: off the main actor.
    nonisolated static func password(for ledgerID: UUID) async throws -> String? {
        try await Task.detached(priority: .utility) { try AutoBackupPassword(ledgerID: ledgerID).read() }.value
    }
    nonisolated static func savePassword(_ password: String, for ledgerID: UUID) async throws {
        try await Task.detached(priority: .utility) { try AutoBackupPassword(ledgerID: ledgerID).save(password) }.value
    }
    nonisolated static func forgetPassword(for ledgerID: UUID) async {
        _ = await Task.detached(priority: .utility) { try? AutoBackupPassword(ledgerID: ledgerID).delete() }.value
    }

    nonisolated private static func write(_ ledger: Ledger, password: String, bookmark: Data, at date: Date) throws -> Data? {
        var stale = false
        let resolving: URL.BookmarkResolutionOptions = .withoutUI
        let creating: URL.BookmarkCreationOptions = .minimalBookmark
        let folder = try URL(resolvingBookmarkData: bookmark, options: resolving, relativeTo: nil, bookmarkDataIsStale: &stale)
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let data = try Backup.exportEncrypted(ledger, password: password)
        let filename = "余白备份-" + Dates.text(date) + "-" + UUID().uuidString + ".yubaibackup"
        let target = folder.appendingPathComponent(filename)
        var coordinationError: NSError?
        var writeError: Error?
        var wrote = false
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: target, options: [], error: &coordinationError) { url in
            do { try data.write(to: url, options: .atomic); wrote = true }
            catch { writeError = error }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
        guard wrote else { throw CocoaError(.fileWriteUnknown) }
        return stale ? try? folder.bookmarkData(options: creating, includingResourceValuesForKeys: nil, relativeTo: nil) : nil
    }
}

@MainActor extension AppStore {
    func runAutomaticBackupIfDue() { WeeklyBackupAccess.shared.start(in: self) }
}
