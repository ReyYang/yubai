import XCTest

final class Batch4SettingsRebuildTests: YubaiUITestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }
    override func tearDownWithError() throws { app.terminate(); try super.tearDownWithError() }

    private func launch(_ fixture: [String], dark: Bool = false) {
        app.launchArguments = fixture + ["-YubaiTheme", dark ? "dark" : "light", "-YubaiLogSettingsRenderCounts",
                                         "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        XCTAssertTrue(launchApp(app))
    }

    private func launchScript(_ script: String) {
        app.launchArguments = ["--test-ledger", UUID().uuidString, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["YUBAI_UI_TEST_SCRIPT"] = script
        app.launchEnvironment["DEEPSEEK_API_KEY"] = ""
        XCTAssertTrue(launchApp(app))
    }

    private func element(_ id: String) -> XCUIElement { control(id, in: app) }
    private func tap(_ id: String) {
        tapControl(element(id), in: app, settles: !id.hasPrefix("keypad_"), reveals: !id.hasPrefix("keypad_"))
    }
    private func label(_ id: String, contains text: String) {
        let target = element(id)
        XCTAssertTrue(UIConditionWait.run(timeout: 8, read: { target.exists && target.label.contains(text) }),
                      "\(id) does not contain \(text): \(target.label)")
    }
    private func keys(_ input: String) { for digit in input { tap("keypad_" + String(digit)) } }

    func testSettingsRowsShowLiveValuesAndRoute() {
        launch(["-YubaiSettingsFixture", "main"])
        label("settingsCycle", contains: "每月 10 日")
        label("settingsSaving", contains: "5,000.00")
        label("settingsRecurring", contains: "386.00")
        label("openIntelligencePrivacy", contains: "DeepSeek")
        XCTAssertFalse(element("settingsICloud").exists)
        tap("settingsRecurring")
        XCTAssertTrue(element("recurringScroll").waitForExistence(timeout: 5))
        label("recurringTotal", contains: "386.00")
        tap("BackButton")
        tap("openCategories")
        XCTAssertTrue(element("category_购物").waitForExistence(timeout: 5))
        tap("category_购物")
        XCTAssertTrue(element("addSubcategory").waitForExistence(timeout: 5))
    }

    /// 固定收支「+」opens 加固定收支; the name tile follows the name until 图标 picks one, and 加上 lists the plan.
    func testPlusAddsAFixedFlowWithAPickedIcon() {
        launch(["-YubaiSettingsFixture", "recurring"])
        XCTAssertTrue(element("recurringScroll").waitForExistence(timeout: 5))
        XCTAssertEqual(element("navAdd").label, "加固定收支")
        tap("navAdd")
        XCTAssertTrue(element("fixedFlowEditor").waitForExistence(timeout: 5))
        let name = app.textFields["fixedFlowTitle"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Netflix")
        label("fixedFlowIcon", contains: "Netflix")
        // 金额 takes the slot's keypad; the system keyboard steps down for it.
        tap("fixedFlowAmount")
        keys("68")
        let amount = element("fixedFlowAmount")
        XCTAssertTrue(UIConditionWait.run(timeout: 8, read: { (amount.value as? String)?.contains("68") == true }))
        // The tile takes the keyboard down as it opens 图标.
        tap("fixedFlowIcon")
        XCTAssertTrue(element("planIconSheet").waitForExistence(timeout: 5))
        XCTAssertEqual(element("planIcon_auto").label, "自动")
        // Spotify sits past 常用: the search finds it.
        let search = app.textFields["planIconSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("Spotify")
        tap("planIcon_spotify")
        tap("planIconDone")
        XCTAssertTrue(waitForDisappearance(element("planIconSheet")))
        label("fixedFlowIcon", contains: "Spotify")
        name.tap(); name.typeText(" 家庭")
        label("fixedFlowIcon", contains: "Spotify")
        tap("fixedFlowIcon")
        XCTAssertTrue(element("planIcon_spotify").isSelected, "the pick is preselected")
        tap("planIconDone")
        XCTAssertTrue(waitForDisappearance(element("planIconSheet")))
        // A new plan repeats: 其他 offers no 一次 (the page lists only repeating plans).
        // The editor's own identifier covers its chips', so they are found by label.
        let other = app.buttons["其他"]
        tapControl(other, in: app)
        XCTAssertTrue(app.buttons["每周"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["一次"].exists)
        tapControl(other, in: app)
        let add = app.buttons["加上"]
        tapControl(add, in: app)
        XCTAssertTrue(waitForDisappearance(add))
        let row = element("subscription_Netflix 家庭")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        // Reopened, the plan keeps the picked icon.
        tapControl(row, in: app)
        XCTAssertTrue(element("fixedFlowEditor").waitForExistence(timeout: 5))
        label("fixedFlowIcon", contains: "Spotify")
        tap("fixedFlowIcon")
        XCTAssertTrue(element("planIcon_spotify").waitForExistence(timeout: 5))
        XCTAssertTrue(element("planIcon_spotify").isSelected, "the saved icon is selected")
    }

    /// 改固定收支「停掉」with a period due offers settle or skip; the plan moves to 已停掉, where 删除 (confirmed) removes it.
    func testStopFixedFlowThenDeleteFromStoppedList() {
        launch(["-YubaiSettingsFixture", "recurring"])
        XCTAssertTrue(element("recurringScroll").waitForExistence(timeout: 5))
        XCTAssertFalse(element("recurringStoppedSection").exists)
        let row = element("subscription_超级猩猩")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        tapControl(row, in: app)
        XCTAssertTrue(element("fixedFlowEditor").waitForExistence(timeout: 5))
        tap("fixedFlowStop")
        XCTAssertTrue(element("fixedFlowStopSheet").waitForExistence(timeout: 5))
        XCTAssertTrue(element("fixedFlowStopSettle").exists, "a due period offers 记一笔再停")
        tap("fixedFlowStopSkip")
        XCTAssertTrue(waitForDisappearance(element("fixedFlowEditor")))
        XCTAssertTrue(waitForDisappearance(row))
        label("toastMessage", contains: "已停掉「超级猩猩」")
        let stopped = element("stoppedFixed_超级猩猩")
        XCTAssertTrue(stopped.waitForExistence(timeout: 5))
        // The undo toast sits over the last row of the page until it goes.
        XCTAssertTrue(waitForDisappearance(element("toastMessage")))
        tapControl(stopped, in: app)
        XCTAssertTrue(element("stoppedFixedSheet").waitForExistence(timeout: 5))
        XCTAssertTrue(element("stoppedFixedResume").exists)
        tap("stoppedFixedDelete")
        XCTAssertTrue(element("stoppedFixedDeleteSheet").waitForExistence(timeout: 5))
        tap("stoppedFixedDeleteConfirm")
        XCTAssertTrue(waitForDisappearance(stopped))
        label("toastMessage", contains: "已删除「超级猩猩」")
        XCTAssertFalse(element("recurringStoppedSection").exists)
        XCTAssertFalse(element("subscription_超级猩猩").exists)
    }

    /// The keyboard never covers 加上: with the amount focused it sits above the keyboard and still adds.
    func testKeyboardKeepsAddAboveIt() {
        // The on-screen keyboard even if the simulator has a hardware keyboard connected.
        launch(["-YubaiSettingsFixture", "recurring", "-YubaiSoftwareKeyboard"])
        XCTAssertTrue(element("recurringScroll").waitForExistence(timeout: 5))
        tap("navAdd")
        XCTAssertTrue(element("fixedFlowEditor").waitForExistence(timeout: 5))
        let name = app.textFields["fixedFlowTitle"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("房租")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        // The editor's own identifier covers its children's, so 加上 is found by label.
        let add = app.buttons["加上"]
        XCTAssertTrue(waitForStableFrame(add))
        XCTAssertLessThanOrEqual(add.frame.maxY, keyboard.frame.minY, "加上 \(add.frame) under the keyboard \(keyboard.frame)")
        // The amount swaps the keyboard for the keypad in the same slot; 加上 stays above it.
        tap("fixedFlowAmount")
        keys("3000")
        // The editor's identifier covers the slot's, so the keypad's top row stands for it.
        let topKey = element("keypad_1")
        XCTAssertTrue(topKey.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForStableFrame(add))
        XCTAssertLessThanOrEqual(add.frame.maxY, topKey.frame.minY, "加上 \(add.frame) under the keypad \(topKey.frame)")
        XCTAssertTrue(add.isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "fixedFlowKeyboard"; shot.lifetime = .keepAlways; self.add(shot)
        add.tap()
        XCTAssertTrue(waitForDisappearance(add))
        XCTAssertTrue(element("subscription_房租").waitForExistence(timeout: 5))
    }

    func testCycleSheetPreviewsAndSavesWeekendShift() {
        launch(["-YubaiSettingsFixture", "cycle"])
        XCTAssertTrue(element("cycleSheet").waitForExistence(timeout: 5))
        label("cyclePreviewRange", contains: "11.10 – 12.09")
        tap("cycleDay_15")
        label("cyclePreviewRange", contains: "11.15 – 12.14")
        tap("cycleDone")
        XCTAssertTrue(waitForDisappearance(element("cycleSheet")))
        label("settingsCycle", contains: "每月 15 日")
    }

    func testKeyRowEditsInPlace() {
        launch(["-YubaiSettingsFixture", "ai"])
        XCTAssertTrue(element("aiSettingsScroll").waitForExistence(timeout: 5))
        let key = element("openCloudKey")
        XCTAssertTrue(UIConditionWait.run(timeout: 8, read: { (key.value as? String)?.contains("sk-…3f2a") == true }), "\(String(describing: key.value))")
        tap("assistantTone_温和")
        XCTAssertTrue(element("assistantTone_温和").isSelected)
        // Tapping the row opens the field right there; no sheet slides up over the page.
        tap("openCloudKey")
        XCTAssertTrue(element("apiKeyField").waitForExistence(timeout: 5))
        XCTAssertTrue(element("aiSettingsScroll").exists)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "apiKeyInline"; shot.lifetime = .keepAlways; add(shot)
    }

    func testAddAccountFromAssetsAndArchiveFromEdit() {
        launch(["-YubaiAssetsFixture"])
        tap("overviewAddAccount")
        XCTAssertTrue(element("accountAddPage").waitForExistence(timeout: 5))
        tap("accountType_credit")
        keys("1200")
        label("accountBalance", contains: "1,200")
        tap("saveAccount")
        XCTAssertTrue(waitForDisappearance(element("accountAddPage")))
        XCTAssertTrue(element("overviewAccount_信用卡").waitForExistence(timeout: 5))
        label("overviewAccount_信用卡", contains: "−1,200.00")
        tap("overviewAccount_信用卡")
        tap("editAccount")
        XCTAssertTrue(element("accountEditScroll").waitForExistence(timeout: 5))
        tap("archiveAccount")
        tap("confirmAction")
        XCTAssertTrue(waitForDisappearance(element("accountEditScroll")))
        XCTAssertTrue(waitForDisappearance(element("accountDetailPage")))
        XCTAssertTrue(element("assetsPage").waitForExistence(timeout: 5))
        XCTAssertFalse(element("overviewAccount_信用卡").exists)
    }

    func testArchiveInvestmentAccountFromAssets() {
        launch(["-YubaiAssetsFixture"])
        XCTAssertTrue(element("overviewAccount_基金").waitForExistence(timeout: 5))
        tap("overviewAccount_基金")
        XCTAssertTrue(element("accountDetailPage").waitForExistence(timeout: 5))
        label("overviewAccountBalance", contains: "41,236.00")
        label("overviewAccountReconciled", contains: "11.01")
        tap("editAccount")
        XCTAssertTrue(element("accountEditScroll").waitForExistence(timeout: 5))
        tap("archiveAccount")
        tap("confirmAction")
        XCTAssertTrue(waitForDisappearance(element("accountEditScroll")))
        XCTAssertTrue(waitForDisappearance(element("accountDetailPage")))
        XCTAssertTrue(element("assetsPage").waitForExistence(timeout: 5))
        XCTAssertFalse(element("overviewAccount_基金").exists)
        XCTAssertFalse(element("overviewInvest_基金").exists)
    }

    /// M42: while one onboarding step crossfades into the next, the new step takes no input.
    private func waitForStepCrossfade() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }

    func testNewLedgerOnboardsInOneSave() {
        launchScript("empty")
        XCTAssertTrue(element("onboardScene").waitForExistence(timeout: 10))
        tap("onboardDay_10"); tap("onboardNext")
        waitForStepCrossfade()
        keys("18500")
        tap("settingsChip_370000")
        label("onboardSavingAmount", contains: "3,700")
        tap("onboardNext")
        waitForStepCrossfade()
        // The balance opens in place under the tile and takes the keypad; tapping the tile again folds it.
        tap("onboardAccount_储蓄卡"); tap("onboardAccount_储蓄卡")
        XCTAssertTrue(element("onboardBalancePanel").waitForExistence(timeout: 5))
        keys("32180"); tap("onboardAccount_储蓄卡")
        XCTAssertTrue(waitForDisappearance(element("onboardBalancePanel")))
        label("onboardLiquidCash", contains: "32,180.00")
        tap("onboardNext")
        XCTAssertTrue(waitForDisappearance(element("onboardScene")))
        XCTAssertTrue(element("openSettings").waitForExistence(timeout: 5))
        tap("openSettings")
        label("settingsCycle", contains: "每月 10 日")
        label("settingsSaving", contains: "3,700.00")
    }
}
