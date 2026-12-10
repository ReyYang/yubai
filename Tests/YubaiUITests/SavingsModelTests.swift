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
        label("overviewRemainingSaving", contains: "这个月要攒")
        XCTAssertTrue(element("overviewCashSpendable").exists)
        attach("yhu8-assets-light")

        tap("overviewReserve")
        XCTAssertTrue(element("reservePage").waitForExistence(timeout: 5))
        let beforeLabel = element("reserveTotal").label
        tap("reservePut")
        XCTAssertTrue(element("reserveKeypad").waitForExistence(timeout: 5))
        XCTAssertFalse(element("putBackPlan").exists, "YHU-8 removed dual allocation segmented control")
        XCTAssertFalse(element("putBackExtra").exists, "YHU-8 removed dual allocation segmented control")
        keys("2000")
        label("reservePutBackPreview", contains: "还能花")
        attach("yhu8-reserve-put")

        tap("saveQuickEntry")
        XCTAssertTrue(waitForDisappearance(element("reserveKeypad")))
        XCTAssertTrue(UIConditionWait.run(timeout: 5, read: { self.element("reserveTotal").label != beforeLabel }))
        let transferRow = element("reserveLine_0")
        XCTAssertTrue(transferRow.waitForExistence(timeout: 5))
        attach("yhu8-reserve-after-put")
        transferRow.swipeLeft()
        let deleteButton = app.buttons["删除"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5))
        deleteButton.tap()
        XCTAssertTrue(element("undoLastChange").waitForExistence(timeout: 5))
        XCTAssertTrue(UIConditionWait.run(timeout: 5, read: { self.element("reserveTotal").label == beforeLabel }))
        tap("undoLastChange")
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
        // The balance opens in place under the tile and takes the keypad; tapping the tile again folds it.
        tap("onboardAccount_储蓄卡"); tap("onboardAccount_储蓄卡")
        XCTAssertTrue(element("onboardBalancePanel").waitForExistence(timeout: 5))
        keys("3000"); tap("onboardAccount_储蓄卡")
        XCTAssertTrue(waitForDisappearance(element("onboardBalancePanel")))
        // The balance opens in place under the tile and takes the keypad; tapping the tile again folds it.
        tap("onboardAccount_信用卡"); tap("onboardAccount_信用卡")
        XCTAssertTrue(element("onboardBalancePanel").waitForExistence(timeout: 5))
        keys("1000"); tap("onboardAccount_信用卡")
        XCTAssertTrue(waitForDisappearance(element("onboardBalancePanel")))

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
        attach("yhu8-home-shortfall-dark-ax1")

        tap("tab_insights")
        tap("overviewSegment_资产")
        XCTAssertTrue(element("assetsPage").waitForExistence(timeout: 5))
        XCTAssertTrue(element("overviewLiquidCash").exists)
        XCTAssertTrue(element("overviewReserve").exists)
        XCTAssertTrue(element("overviewRemainingSaving").exists)
        XCTAssertTrue(element("overviewCashSpendable").exists)
        attach("yhu8-assets-dark-ax1")
    }

    func testHomeOverspendHasNoCoverBar() {
        launch(["-YubaiHomeFixture", "over"])
        XCTAssertTrue(element("fundsFormula").waitForExistence(timeout: 8))
        XCTAssertFalse(element("coverFromReserve").exists, "YHU-8 removes overspend 补上 bar from home")
        attach("yhu8-home-overspend")
    }

    func testHomeLeftoverFullAndCappedCards() {
        launch(["-YubaiHomeFixture", "leftover"])
        XCTAssertTrue(element("homeLeftoverCard").waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["上期多剩 1,200.00"].exists)
        label("leftoverSave", contains: "并进存着")
        attach("yhu8-home-leftover")
        tap("leftoverSave")
        XCTAssertTrue(waitForDisappearance(element("homeLeftoverCard")))

        app.terminate()
        launch(["-YubaiHomeFixture", "leftover-capped"])
        XCTAssertTrue(element("homeLeftoverCard").waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["上期多剩 1,200.00"].exists)
        XCTAssertTrue(app.staticTexts["当前还能花 300.00"].exists)
        label("leftoverSave", contains: "存 300.00 进存着")
        attach("yhu8-home-leftover-capped")
    }

    func testHomeShortfallTruncatedShowsSubFact() {
        launch(["-YubaiHomeFixture", "shortfall-truncated"])
        XCTAssertTrue(element("homeShortfallCard").waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["上期少存 4,000.00"].exists)
        XCTAssertTrue(app.staticTexts["含冲抵存着 1,000.00"].exists)
        attach("yhu8-home-shortfall-truncated")

        // Tap 下期补齐 -> 还能花公式页「这个月要攒」shows 含补上期 4,000.00 subtitle.
        tap("shortfallMakeUp")
        XCTAssertTrue(waitForDisappearance(element("homeShortfallCard")))
        tap("fundsFormula")
        XCTAssertTrue(element("formulaRow_saving").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["含补上期 4,000.00"].exists)
        attach("yhu8-formula-saving-subtitle")

        // Open 存着 to verify 10 月结期冲抵 amber line appears cleanly.
        tap("BackButton")
        tap("tab_insights")
        tap("overviewSegment_资产")
        tap("overviewReserve")
        XCTAssertTrue(element("reservePage").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["10 月结期冲抵"].waitForExistence(timeout: 5))
        attach("yhu8-reserve-truncated-line")
    }

    func testReviewNegativeSavedUsesAmberTint() {
        launch(["-YubaiReviewFixture", "negative"])
        XCTAssertTrue(element("overviewSaved").waitForExistence(timeout: 8))
        label("overviewSaved", contains: "−3,345.60")
        attach("yhu8-review-negative-saved")
    }

    func testDirectDepositBillCardShowsPutIntoReserve() {
        launch(["-YubaiBillFixture", "direct-deposit"])
        XCTAssertTrue(element("billFloatingCard").waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["放进存着 · 现存"].exists)
        attach("yhu8-bill-direct-deposit")
    }

    func testEntrySubcategoryStripAndSearchTabBarAnchor() {
        launch(["-YubaiHomeFixture", "normal"])
        // 1. Search keyboard keeps tab bar anchored at bottom of screen.
        let tabBarBefore = element("mainNavigation").frame
        tap("openLedgerSearch")
        let searchField = element("entriesSearch")
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        XCTAssertTrue(UIConditionWait.run(timeout: 5, read: { self.app.keyboards.firstMatch.exists }))
        let tabBarDuring = element("mainNavigation").frame
        XCTAssertEqual(tabBarDuring.maxY, tabBarBefore.maxY, accuracy: 4, "Tab bar must stay anchored at screen bottom behind keyboard")
        attach("yhu8-search-keyboard-tabbar")
        tap("entriesSearchCancel")
        XCTAssertTrue(waitForDisappearance(searchField))

        // 2. Entry sheet drawer + 1-step inline subcategory strip + pre-expanded All Categories panel.
        tap("addEntry")
        XCTAssertTrue(element("entryCategory_购物").waitForExistence(timeout: 8))
        tap("entryCategory_购物")
        XCTAssertTrue(element("entrySubcategoryStrip").waitForExistence(timeout: 5))
        XCTAssertTrue(element("entrySubcategory_数码配件").exists)
        attach("yhu8-entry-subcategory-strip")
        tap("entrySubcategory_数码配件")
        tap("entryCategoryMore")
        XCTAssertTrue(element("entryCategoryPicker").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["只记购物"].exists)
        attach("yhu8-entry-all-preexpanded")
    }

    func testBudgetSwipeDeleteUndoAndFrequentManualCRUD() {
        launch(["-YubaiBudgetFixture", "edit"])
        let foodBudget = element("editBudget_吃饭")
        XCTAssertTrue(foodBudget.waitForExistence(timeout: 8))
        XCTAssertFalse(element("deleteBudget_吃饭").exists, "YHU-8 3B removes leading inline delete button")
        attach("yhu8-budget-edit")

        // Verify tapping the amount pill opens keypad without a top-right Delete button (3B).
        foodBudget.tap()
        let keypadAmount = element("budgetKeypadAmount")
        XCTAssertTrue(keypadAmount.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["deleteBudgetKeypad"].exists, "YHU-8 3B removes keypad delete button")
        attach("yhu8-budget-keypad")
        tap("cancelBudgetKeypad")
        XCTAssertTrue(waitForDisappearance(keypadAmount))

        // Sole delete entry: native trailing swipe delete + 4s undo toast.
        XCTAssertTrue(waitForStableFrame(foodBudget))
        let rowFrame = foodBudget.frame
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: rowFrame.maxX - window.frame.minX,
                                 dy: rowFrame.midY - window.frame.minY))
        let end = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: max(40, rowFrame.maxX - 150) - window.frame.minX,
                                 dy: rowFrame.midY - window.frame.minY))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        let deleteButton = app.buttons["删除"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5))
        attach("yhu8-budget-swipe-delete")
        deleteButton.tap()
        XCTAssertTrue(waitForDisappearance(foodBudget))
        XCTAssertTrue(element("undoLastChange").waitForExistence(timeout: 5))
        attach("yhu8-budget-deleted-undo")
        tap("undoLastChange")
        XCTAssertTrue(foodBudget.waitForExistence(timeout: 5))

        // Navigate back and open Frequent management via long-press on + 记一笔.
        tap("BackButton")
        let addBtn = element("addEntry")
        XCTAssertTrue(addBtn.waitForExistence(timeout: 8))
        addBtn.press(forDuration: 0.8)
        XCTAssertTrue(element("manageQuickRepeats").waitForExistence(timeout: 5))
        tap("manageQuickRepeats")
        XCTAssertTrue(element("frequentEntriesPage").waitForExistence(timeout: 5))
        attach("yhu8-frequent-empty")

        tap("addFrequentButton")
        XCTAssertTrue(element("frequentEditorSheet").waitForExistence(timeout: 5))
        let purpose = element("frequentEntryPurpose")
        purpose.tap()
        purpose.typeText("测试午饭")
        // 金额 takes the slot's keypad.
        tap("frequentEntryAmount")
        keys("28")
        attach("yhu8-frequent-create")
        tap("saveFrequentEntry")
        XCTAssertTrue(waitForDisappearance(element("frequentEditorSheet")))
        XCTAssertTrue(element("frequentEntry_0").waitForExistence(timeout: 5))
        label("frequentEntry_0", contains: "测试午饭")
        attach("yhu8-frequent-list")
    }
}
