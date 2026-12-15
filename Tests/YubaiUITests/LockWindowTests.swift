import XCTest

/// YHU-31: the lock sits in its own window over the app. Locking with the keyboard up and a search typed puts the
/// keyboard away and hides the pages from accessibility without taking them down; unlocking finds them as they were.
final class LockWindowTests: YubaiUITestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws { app.terminate(); try super.tearDownWithError() }

    private func element(_ id: String) -> XCUIElement { control(id, in: app) }
    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func tap(_ id: String) {
        tapControl(element(id), in: app, settles: !id.hasPrefix("keypad_"), reveals: !id.hasPrefix("keypad_"))
    }
    private func keys(_ input: String) { for digit in input { tap("keypad_" + String(digit)) } }
    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    private func unlock() {
        XCTAssertTrue(any("lockedPage").waitForExistence(timeout: 10))
        tap("unlock")
        XCTAssertTrue(waitForDisappearance(any("lockedPage")))
    }

    func testLockKeepsTheTypedSearchAndHidesThePages() {
        app.launchArguments = ["--test-ledger", UUID().uuidString, "-YubaiTheme", "light",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["YUBAI_UI_TEST_SCRIPT"] = "empty"
        app.launchEnvironment["YUBAI_UI_TEST_LOCK"] = "1"
        app.launchEnvironment["DEEPSEEK_API_KEY"] = ""
        guard launchApp(app) else { return }

        // A cold start under the lock draws nothing of the ledger behind it.
        XCTAssertTrue(any("lockedPage").waitForExistence(timeout: 10))
        XCTAssertFalse(any("onboardScene").exists)
        attach("lock-cold-start")
        unlock()

        XCTAssertTrue(element("onboardScene").waitForExistence(timeout: 10))
        tap("onboardDay_10"); tap("onboardNext")
        waitForStepCrossfade()
        keys("18500")
        tap("settingsChip_370000")
        tap("onboardNext")
        waitForStepCrossfade()
        tap("onboardAccount_储蓄卡"); tap("onboardAccount_储蓄卡")
        XCTAssertTrue(element("onboardBalancePanel").waitForExistence(timeout: 5))
        keys("32180"); tap("onboardAccount_储蓄卡")
        XCTAssertTrue(waitForDisappearance(element("onboardBalancePanel")))
        tap("onboardNext")
        XCTAssertTrue(waitForDisappearance(element("onboardScene")))

        // Search typed, keyboard up.
        tap("openLedgerSearch")
        let field = app.textFields["entriesSearch"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("打车")
        XCTAssertTrue(UIConditionWait.run(timeout: 5, read: { self.app.keyboards.firstMatch.exists }))

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))

        // Locked: the lock screen only. The keyboard went down; the search page is still there, hidden.
        XCTAssertTrue(any("lockedPage").waitForExistence(timeout: 10))
        XCTAssertTrue(UIConditionWait.run(timeout: 5, read: { !self.app.keyboards.firstMatch.exists }), "the keyboard stays over the lock")
        XCTAssertFalse(any("entriesSearch").exists, "VoiceOver reaches the pages under the lock")
        XCTAssertFalse(any("mainNavigation").exists, "VoiceOver reaches the pages under the lock")
        attach("lock-over-search")

        unlock()
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the search page was taken down")
        XCTAssertEqual(field.value as? String, "打车", "the typed search was lost")
        attach("unlocked-search-kept")
    }

    private func waitForStepCrossfade() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }
}
