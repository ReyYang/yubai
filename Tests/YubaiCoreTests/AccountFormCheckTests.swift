import XCTest
@testable import YubaiCore

final class AccountFormCheckTests: XCTestCase {
    private func ledger() -> (Ledger, Account) {
        var ledger = Ledger()
        let account = Account(name: "招行储蓄", balance: 100_00, at: Date(timeIntervalSinceReferenceDate: 0))
        ledger.accounts = [account]
        return (ledger, account)
    }

    func testDuplicateNameIsTheNameRow() {
        let (ledger, _) = ledger()
        XCTAssertEqual(AccountFormCheck.nameProblem(" 招行储蓄 ", in: ledger), .init(field: .name, message: "已有同名账户"))
        XCTAssertNil(AccountFormCheck.nameProblem("招行信用卡", in: ledger))
        XCTAssertNil(AccountFormCheck.nameProblem("", in: ledger))
    }

    func testEditingKeepsItsOwnName() {
        let (ledger, account) = ledger()
        XCTAssertNil(AccountFormCheck.nameProblem("招行储蓄", excluding: account.id, in: ledger))
    }

    func testOnlyTheTopmostProblem() {
        let (ledger, _) = ledger()
        XCTAssertEqual(AccountFormCheck.firstProblem(name: "招行储蓄", balance: Money.limit + 1, in: ledger)?.field, .name)
        XCTAssertEqual(AccountFormCheck.firstProblem(name: "现金", balance: Money.limit + 1, in: ledger)?.field, .balance)
        XCTAssertNil(AccountFormCheck.firstProblem(name: "现金", balance: 0, in: ledger))
    }

    func testMatchesWhatTheWriteRejects() {
        var (ledger, _) = ledger()
        XCTAssertThrowsError(try Accounts.add(.init(name: "招行储蓄", kind: .bank, balance: 0), in: &ledger, now: Date()))
    }

    /// 首次打开: the picked accounts are not in the ledger yet, so the check runs on their names.
    func testNamesNotYetInALedger() {
        XCTAssertEqual(AccountFormCheck.nameProblem(" 支付宝 ", among: ["储蓄卡", "支付宝"])?.message, "已有同名账户")
        XCTAssertNil(AccountFormCheck.nameProblem("微信零钱", among: ["储蓄卡", "支付宝"]))
        XCTAssertNil(AccountFormCheck.nameProblem("  ", among: [""]))
    }
}
