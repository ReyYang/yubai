#if DEBUG
import XCTest
import YubaiCore
@testable import YubaiApp

/// 首次打开: a card's name is checked against every other card, picked or not, because any of them
/// can be picked later and all picked cards are created together on 开始用余白.
@MainActor
final class OnboardingNameCheckTests: XCTestCase {
    private func card(_ draft: OnboardingDraft, _ name: String) -> OnboardingAccount {
        draft.accounts.first { $0.name == name }!
    }

    func testRenamingToAnUnpickedCardsNameIsCaught() {
        let draft = OnboardingDraft()
        let savings = card(draft, "储蓄卡")
        // 现金 is not picked yet: renaming 储蓄卡 to 现金 must still be refused, or picking 现金 later fails on save.
        XCTAssertFalse(card(draft, "现金").selected)
        XCTAssertEqual(AccountFormCheck.nameProblem("现金", among: draft.names(except: savings.id))?.message, "已有同名账户")
    }

    func testACardKeepingItsOwnNameIsFine() {
        let draft = OnboardingDraft()
        let savings = card(draft, "储蓄卡")
        XCTAssertNil(AccountFormCheck.nameProblem("储蓄卡", among: draft.names(except: savings.id)))
        XCTAssertNil(AccountFormCheck.nameProblem("招行储蓄卡", among: draft.names(except: savings.id)))
    }

    func testANewCardFromOtherAccountsIsCheckedAgainstAllCards() {
        let draft = OnboardingDraft()
        // 其他账户 adds a card with no `editing`: nothing is excluded.
        XCTAssertEqual(AccountFormCheck.nameProblem("支付宝", among: draft.names(except: nil))?.message, "已有同名账户")
        XCTAssertNil(AccountFormCheck.nameProblem("公积金", among: draft.names(except: nil)))
    }
}
#endif
