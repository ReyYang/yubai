import XCTest

/// 设置 · 心愿与回顾 routes to its three pages; 导入账单 opens import.
final class SettingsHubTests: YubaiUITestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws { app.terminate(); try super.tearDownWithError() }

    private func launch(_ fixture: String) {
        app.launchArguments = ["-YubaiSettingsFixture", fixture, "-YubaiTheme", "light",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        XCTAssertTrue(launchApp(app))
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func tap(_ id: String) { tapControl(control(id, in: app), in: app) }

    func testHubRowsOpenTheirPages() {
        launch("main")
        XCTAssertTrue(any("openWishesHub").waitForExistence(timeout: 8))
        XCTAssertTrue(any("openWishesHub").label.contains("2 件心愿"))
        tap("openWishesHub")
        XCTAssertTrue(any("wishesHubPage").waitForExistence(timeout: 5))
        for (row, page) in [("openWishlist", "wishlistPage"), ("openWeekly", "weeklyReviewPage"), ("openProfile", "profilePage")] {
            tap(row)
            XCTAssertTrue(any(page).waitForExistence(timeout: 5), page)
            tap("BackButton")
            XCTAssertTrue(any("wishesHubPage").waitForExistence(timeout: 5))
        }
    }

    /// 消费观 keeps one back button after 加一条原则 saves and its toast has come and gone; that button and the
    /// edge swipe both go back.
    func testAddingAPrincipleKeepsOneBackButton() {
        launch("main")
        tap("openWishesHub")
        func openProfile() {
            tap("openProfile")
            XCTAssertTrue(any("profilePage").waitForExistence(timeout: 5))
        }
        openProfile()
        tap("addPrinciple")
        tap("principleSuggestion_每天用得上的，愿意多花")
        tap("savePrinciple")
        XCTAssertTrue(waitForDisappearance(any("principleText")))
        XCTAssertTrue(any("profilePrinciple_每天用得上的，愿意多花").waitForExistence(timeout: 5))
        let back = app.buttons.matching(identifier: "BackButton")
        // The save's toast redraws the navigation item: count while it shows and again once it has gone.
        let toast = any("toastBody")
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertEqual(back.count, 1)
        XCTAssertTrue(waitForDisappearance(toast, timeout: 15))
        XCTAssertTrue(waitForStableFrame(back.firstMatch))
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "profileAfterPrinciple"; shot.lifetime = .keepAlways; self.add(shot)
        XCTAssertEqual(back.count, 1)
        // The one left is the DS item: tapping it goes back.
        tap("BackButton")
        XCTAssertTrue(any("wishesHubPage").waitForExistence(timeout: 5))
        XCTAssertTrue(waitForDisappearance(any("profilePage")))
        // Edge swipe still goes back too, once the push has landed (the swipe is refused mid-transition).
        openProfile()
        XCTAssertEqual(back.count, 1)
        XCTAssertTrue(waitForStableFrame(back.firstMatch))
        // The synthesized drag stops dead before it lifts, so the pop completes on distance alone (past half the
        // width). On a loaded simulator the gesture is recognized late and tracks short of the finger: a swipe to 70%
        // was seen to leave the page at about half and snap back. Swipe nearly across so the tracked part stays well past half.
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 2, dy: 0))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: app.frame.width * 0.95, dy: 0)))
        XCTAssertTrue(any("wishesHubPage").waitForExistence(timeout: 5))
        XCTAssertTrue(waitForDisappearance(any("profilePage")))
    }

    func testImportHistoryOpensImport() {
        launch("main")
        tap("openImportHistory")
        tap("importBills")
        XCTAssertTrue(any("importPage").waitForExistence(timeout: 5))
    }
}
