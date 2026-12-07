import XCTest

final class SavingsModelTests: YubaiUITestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws { app.terminate(); try super.tearDownWithError() }

    private func launch(_ args: [String], dark: Bool = false, ax1: Bool = false) {
        app.launchArguments = args + [
            "-YubaiTheme", dark ? "dark" : "light",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        if ax1 {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityMedium"]
        }
        XCTAssertTrue(launchApp(app))
    }

    private func launchEmptyLedger() {
        app.launchArguments = [
            "--test-ledger", UUID().uuidString,
            "-YubaiTheme", "light",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        app.launchEnvironment["YUBAI_UI_TEST_SCRIPT"] = "empty"
        app.launchEnvironment["DEEPSEEK_API_KEY"] = ""
        XCTAssertTrue(launchApp(app))
    }

    private func element(_ id: String) -> XCUIElement { control(id, in: app) }
    private func tap(_ id: String) {
        tapControl(element(id), in: app, settles: !id.hasPrefix("keypad_"), reveals: !id.hasPrefix("keypad_"))
    }
    private func keys(_ input: String) { for digit in input { tap("keypad_" + String(digit)) } }

    private func label(_ id: String, contains text: String) {
        let target = element(id)
        XCTAssertTrue(UIConditionWait.run(timeout: 8, read: { target.exists && target.label.contains(text) }),
                      "\(id) does not contain \(text): \(target.label)")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testAssetsCardAndReservePutBackAllocation() {
        launch(["-YubaiHomeFixture", "normal"])
        tap("tab_insights")
        tap("overviewSegment_资产")
        XCTAssertTrue(element("assetsPage").waitForExistence(timeout: 5))
        XCTAssertTrue(element("overviewLiquidCash").exists)
        XCTAssertTrue(element("overviewReserve").exists)
        XCTAssertTrue(element("overviewRemainingSaving").exists)
        XCTAssertTrue(element("overviewCashSpendable").exists)
        attach("yhu7-1-assets-light")

        tap("overviewReserve")
        XCTAssertTrue(element("reservePage").waitForExistence(timeout: 5))
        let beforeLabel = element("reserveTotal").label
        tap("reservePut")
        XCTAssertTrue(element("reserveKeypad").waitForExistence(timeout: 5))
        XCTAssertTrue(element("putBackPlan").exists)
        XCTAssertTrue(element("putBackExtra").exists)
        keys("2000")
        label("reservePutBackPreview", contains: "剩余要存")
        attach("yhu7-2-reserve-plan")

        tap("putBackExtra")
        label("reservePutBackPreview", contains: "还能花")
        tap("putBackPlan")
        tap("saveQuickEntry")
        XCTAssertTrue(waitForDisappearance(element("reserveKeypad")))
        XCTAssertTrue(UIConditionWait.run(timeout: 5, read: { self.element("reserveTotal").label != beforeLabel }))
    }

    func testEntryInvestmentSideAndReserveShortageBlock() {
        launch(["-YubaiEntryFixture", "deposit"])
        XCTAssertTrue(element("entryInvestmentSide_spendable").waitForExistence(timeout: 8))
        XCTAssertTrue(element("entryInvestmentSide_savings").exists)
        tap("entryInvestmentSide_savings")
        label("entryInvestmentEffect", contains: "还能花不变")
        attach("yhu7-3-entry-invest-savings")

        // Exceed fixture fixedSavings (128,400.00 -> type 999999) to trigger reserve shortage guard.
        for _ in 0..<8 { tap("keypad_⌫") }
        keys("999999")
        label("entryReserveShortage", contains: "存着不足")
        attach("yhu7-3-entry-invest-shortage")
        // DSKeypad keeps 记下 tappable in its quiet state so pressing it shakes and announces the block without saving.
        tap("saveQuickEntry")
        XCTAssertTrue(element("entryReserveShortage").exists)
        XCTAssertTrue(element("saveQuickEntry").exists)
    }

    func testHomeShortfallCardMakeUpResolvesCard() {
        launch(["-YubaiHomeFixture", "shortfall"])
        XCTAssertTrue(element("homeShortfallCard").waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["上期少存 2,000.00"].exists)
        XCTAssertTrue(app.staticTexts["已并入 3,000.00"].exists)
        attach("yhu7-4-home-shortfall-light")
        tap("shortfallMakeUp")
        XCTAssertTrue(waitForDisappearance(element("homeShortfallCard")))
    }

    private func waitForStepCrossfade() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }

    func testOnboardingColdStartChoiceAndNoFalseSalaryWarning() {
        launchEmptyLedger()
        XCTAssertTrue(element("onboardScene").waitForExistence(timeout: 10))
        tap("onboardDay_10"); tap("onboardNext")
        waitForStepCrossfade()
        // Step 2: take-home 18,500, saving 3,700.
        keys("18500")
        tap("settingsChip_370000")
        label("onboardSavingAmount", contains: "3,700")
        tap("onboardNext")
        waitForStepCrossfade()
        // Step 3: cash 3,000 - credit 1,000 = 2,000 <= 3,700 -> cold-start choice appears.
        tap("onboardAccount_储蓄卡"); tap("onboardAccount_储蓄卡")
        XCTAssertTrue(element("accountAddSheet").waitForExistence(timeout: 5))
        keys("3000"); tap("saveAccount")
        XCTAssertTrue(waitForDisappearance(element("accountAddSheet")))
        tap("onboardAccount_信用卡"); tap("onboardAccount_信用卡")
        XCTAssertTrue(element("accountAddSheet").waitForExistence(timeout: 5))
        keys("1000"); tap("saveAccount")
        XCTAssertTrue(waitForDisappearance(element("accountAddSheet")))

        label("onboardNetLiquidCash", contains: "2,000.00")
        XCTAssertTrue(element("onboardStartNextPayday").waitForExistence(timeout: 5))
        XCTAssertTrue(element("onboardStartImmediate").exists)
        attach("yhu7-5-onboard-coldstart")

        tap("onboardNext")
        XCTAssertTrue(waitForDisappearance(element("onboardScene")))
        XCTAssertTrue(element("fundsFormula").waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["工资未到账"].exists)
    }

    func testSavingAmountSheetShareModePreservesCycle() {
        launch(["-YubaiSettingsMoreFixture", "saving"])
        XCTAssertTrue(element("savingSheetMode_fixed").waitForExistence(timeout: 8))
        XCTAssertTrue(element("savingSheetMode_share").exists)
        tap("savingSheetMode_share")
        XCTAssertTrue(app.staticTexts["每笔进账留出"].waitForExistence(timeout: 5))
        attach("yhu7-6-saving-sheet-share")
        tap("settingsChip_25")
        tapControl(app.buttons["完成"], in: app)
        XCTAssertTrue(waitForDisappearance(element("savingSheetMode_share")))
        // 25% of fixture takeHome 18,500.00 = 4,625.00, while payday cycle stays 每月 10 日.
        label("settingsSaving", contains: "4,625.00")
        label("settingsCycle", contains: "每月 10 日")
        // Re-opening confirms .share(25) was persisted rather than overwritten to .fixed.
        tap("settingsSaving")
        XCTAssertTrue(element("savingSheetMode_share").waitForExistence(timeout: 5))
        XCTAssertTrue(element("savingSheetMode_share").isSelected)
        XCTAssertTrue(element("settingsChip_25").isSelected)
    }

    func testDarkAX1AssetsAndShortfallCardStayLegible() {
        launch(["-YubaiHomeFixture", "shortfall"], dark: true, ax1: true)
        XCTAssertTrue(element("homeShortfallCard").waitForExistence(timeout: 8))
        XCTAssertTrue(element("shortfallMakeUp").isHittable)
        XCTAssertTrue(element("shortfallForgive").isHittable)
        attach("yhu7-4-home-shortfall-dark-ax1")

        tap("tab_insights")
        tap("overviewSegment_资产")
        XCTAssertTrue(element("assetsPage").waitForExistence(timeout: 5))
        XCTAssertTrue(element("overviewLiquidCash").exists)
        XCTAssertTrue(element("overviewReserve").exists)
        XCTAssertTrue(element("overviewRemainingSaving").exists)
        XCTAssertTrue(element("overviewCashSpendable").exists)
        attach("yhu7-1-assets-dark-ax1")
    }
}
