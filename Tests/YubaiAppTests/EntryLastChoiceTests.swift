#if DEBUG
import XCTest
import YubaiCore
@testable import YubaiApp

/// 记一笔 opens on the last saved type and account, per ledger, across launches.
@MainActor
final class EntryLastChoiceTests: XCTestCase {
    private var directory: URL!
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("yubai-last-choice-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        suite = "yubai-last-choice-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private func ledger() -> (Ledger, Account, Account) {
        var ledger = Ledger()
        let start = Dates.parse("2026-11-01")!
        let bank = Account(name: "招行", kind: .bank, balance: 1_000_000, at: start)
        let credit = Account(name: "信用卡", kind: .credit, at: start)
        ledger.accounts = [bank, credit]
        ledger.preferences.onboardingComplete = true
        return (ledger, bank, credit)
    }

    /// A store as after a launch: the device's remembered values are read for the open ledger.
    private func launch(_ ledger: Ledger) -> AppStore {
        let store = AppStore(testing: ledger, directory: directory)
        store.entry.habitDefaults = defaults
        store.entry.reset()
        return store
    }

    private func newDraft(_ store: AppStore) -> EntrySheetDraft {
        EntrySheetViewModel(store: store, prefill: nil).draft
    }

    func testTypeAndAccountSurviveARestart() {
        let (ledger, _, credit) = ledger()
        launch(ledger).entry.rememberLastEntry(type: .income, accountID: credit.id)
        let draft = newDraft(launch(ledger))
        XCTAssertEqual(draft.type, .income)
        XCTAssertEqual(draft.accountID, credit.id)
    }

    func testAnArchivedOrDeletedAccountFallsBackToTheDefault() {
        var (ledger, _, credit) = ledger()
        launch(ledger).entry.rememberLastEntry(type: .expense, accountID: credit.id)
        let fresh = newDraft(AppStore(testing: ledger, directory: directory))
        ledger.accounts[1].archived = true
        let archived = newDraft(launch(ledger))
        XCTAssertEqual(archived.accountID, fresh.accountID)
        XCTAssertNotEqual(archived.accountID, credit.id)
        ledger.accounts.removeLast()
        XCTAssertNotEqual(newDraft(launch(ledger)).accountID, credit.id)
    }

    func testEachLedgerRemembersItsOwn() {
        let (first, _, credit) = ledger()
        launch(first).entry.rememberLastEntry(type: .transfer, accountID: credit.id)
        let (other, _, _) = ledger()
        let session = launch(other).entry
        XCTAssertEqual(session.lastEntryType, .expense, "a different ledger starts from 支出")
        XCTAssertNil(session.lastEntryAccountID)
        session.ledgerID = first.id
        XCTAssertEqual(session.lastEntryType, .transfer, "switching back finds the first ledger's choice")
        XCTAssertEqual(session.lastEntryAccountID, credit.id)
    }

    func testWithoutStorageTheyStayInMemoryAndResetClearsThem() {
        let (ledger, bank, _) = ledger()
        let store = AppStore(testing: ledger, directory: directory)
        XCTAssertNil(store.entry.habitDefaults, "unit-test stores never write the person's defaults")
        store.entry.rememberLastEntry(type: .income, accountID: bank.id)
        XCTAssertEqual(store.entry.lastEntryType, .income)
        store.entry.reset()
        XCTAssertEqual(store.entry.lastEntryType, .expense)
        XCTAssertNil(store.entry.lastEntryAccountID)
    }
}
#endif
