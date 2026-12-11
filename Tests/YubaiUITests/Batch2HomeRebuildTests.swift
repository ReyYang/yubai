import XCTest

final class Batch2HomeRebuildTests: YubaiUITestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        app.terminate()
        try super.tearDownWithError()
    }

    private func launch(_ flag: String, _ fixture: String, menu: Bool = false) {
        app.launchArguments = [flag, fixture, "-YubaiTheme", "light", "-YubaiLogHomeRenderCounts",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if menu { app.launchArguments.append("-YubaiBillMenu") }
        launchApp(app)
    }

    private func wait(_ id: String, type: XCUIElement.ElementType = .any) -> XCUIElement {
        let element = app.descendants(matching: type).matching(identifier: id).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 8), id)
        return element
    }

    /// Spec-Gestures 下拉收起 from on top of a key: the sheet takes the drag and the key never types.
    func testSheetDragFromAKeyClosesWithoutTyping() throws {
        launch("-YubaiHomeFixture", "normal")
        tapControl(control("addEntry", in: app), in: app)
        let key = wait("keypad_5", type: .button)
        XCTAssertTrue(waitForStableFrame(key))
        let start = key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 420)))
        XCTAssertTrue(UIConditionWait.run(timeout: 5, read: { !self.app.buttons["keypad_5"].exists }), "sheet did not close")
        tapControl(control("addEntry", in: app), in: app)
        let amount = wait("entryKeypadAmount")
        let value = try XCTUnwrap(amount.value.map { "\($0)" }, "the amount must be readable")
        XCTAssertFalse(value.contains("5"), "the key under the drag typed: \(value)")
    }

    func testHomeHeroPushAndSearchAcrossLedger() {
        launch("-YubaiHomeFixture", "normal")
        wait("fundsFormula", type: .button).tap()
        // YHU-8: HomeFixture(.normal) includes a 1,000.00 investBuy (intoFixedSavings = false)
        // which no longer offsets remainingSaving, so available is 16,848.40.
        XCTAssertTrue(wait("formulaResult").label.contains("16,848.40"))
        wait("BackButton", type: .button).tap()
        wait("openLedgerSearch", type: .button).tap()
        let field = wait("entriesSearch", type: .textField)
        field.tap()
        field.typeText("打车")
        XCTAssertTrue(wait("entriesSearchTotal").label.contains("1 笔"))
        XCTAssertTrue(wait("askHomeSearch", type: .button).label.contains("打车"))
        wait("entriesSearchCancel", type: .button).tap()
        XCTAssertTrue(waitForDisappearance(field))
    }

    /// 已经花了 opens this cycle's bills on 首页 with 取消, and 取消 brings the hero back.
    func testFormulaDrillDownReturnsToHero() {
        launch("-YubaiHomeFixture", "normal")
        wait("fundsFormula", type: .button).tap()
        wait("formulaFact_spent", type: .button).tap()
        XCTAssertTrue(wait("entriesSearchTotal").label.contains("笔"))
        XCTAssertFalse(app.buttons["fundsFormula"].exists)
        wait("entriesSearchCancel", type: .button).tap()
        XCTAssertTrue(wait("fundsFormula", type: .button).exists)
    }

    private func probeReorder(_ label: String, attempts: Int = 1, press: Double, velocity: XCUIGestureVelocity, hold: Double) {
        launch("-YubaiBudgetFixture", "view")
        wait("toggleBudgetEditing", type: .button).tap()
        let shopping = wait("editBudget_购物", type: .button)
        let food = wait("editBudget_吃饭", type: .button)
        var moved = false
        for attempt in 1...attempts where !moved {
            wait("dragBudget_购物").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: press, thenDragTo: wait("dragBudget_吃饭").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)),
                       withVelocity: velocity, thenHoldForDuration: hold)
            moved = UIConditionWait.run(timeout: 4, read: { shopping.frame.minY < food.frame.minY })
            print("REORDER-PROBE \(label) attempt=\(attempt) moved=\(moved)")
        }
        XCTAssertTrue(moved, label)
    }
    func testProbeA1() { probeReorder("A1", attempts: 1, press: 1.5, velocity: .slow, hold: 1.5) }
    func testProbeA2() { probeReorder("A2", attempts: 1, press: 1.5, velocity: .slow, hold: 1.5) }
    func testProbeA3() { probeReorder("A3", attempts: 1, press: 1.5, velocity: .slow, hold: 1.5) }
    func testProbeA4() { probeReorder("A4", attempts: 1, press: 1.5, velocity: .slow, hold: 1.5) }
    func testProbeD1() { probeReorder("D1", attempts: 1, press: 1, velocity: .default, hold: 1) }
    func testProbeD2() { probeReorder("D2", attempts: 1, press: 1, velocity: .default, hold: 1) }
    func testProbeD3() { probeReorder("D3", attempts: 1, press: 1, velocity: .default, hold: 1) }
    func testProbeD4() { probeReorder("D4", attempts: 1, press: 1, velocity: .default, hold: 1) }
    func testProbeE1() { probeReorder("E1", attempts: 1, press: 2, velocity: .slow, hold: 2) }
    func testProbeE2() { probeReorder("E2", attempts: 1, press: 2, velocity: .slow, hold: 2) }
    func testProbeE3() { probeReorder("E3", attempts: 1, press: 2, velocity: .slow, hold: 2) }
    func testProbeE4() { probeReorder("E4", attempts: 1, press: 2, velocity: .slow, hold: 2) }
    func testProbeR1() { probeReorder("R1", attempts: 3, press: 1, velocity: .default, hold: 1) }
    func testProbeR2() { probeReorder("R2", attempts: 3, press: 1, velocity: .default, hold: 1) }
    func testProbeR3() { probeReorder("R3", attempts: 3, press: 1, velocity: .default, hold: 1) }
    func testProbeR4() { probeReorder("R4", attempts: 3, press: 1, velocity: .default, hold: 1) }

    func testBudgetEditKeypadAndHomeOrder() {
        launch("-YubaiBudgetFixture", "view")
        XCTAssertTrue(wait("formulaResult").label.contains("17,848.40"))
        wait("toggleBudgetEditing", type: .button).tap()
        let shopping = wait("editBudget_购物", type: .button)
        let food = wait("editBudget_吃饭", type: .button)
        XCTAssertLessThan(food.frame.minY, shopping.frame.minY)
        // List.onMove outside EditMode reorders through the system drag session, which proposes the drop
        // only after the finger rests on the target: hold before lifting, and drop on the upper part of 吃饭
        // (its center lands after it). Releasing on arrival, as before, put 购物 back where it was.
        let shoppingHandle = wait("dragBudget_购物").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let aboveFood = wait("dragBudget_吃饭").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        shoppingHandle.press(forDuration: 1, thenDragTo: aboveFood, withVelocity: .default, thenHoldForDuration: 1)
        XCTAssertTrue(UIConditionWait.run(timeout: 6, read: { shopping.frame.minY < food.frame.minY }))
        shopping.tap()
        let keypadAmount = wait("budgetKeypadAmount")
        let cancel = wait("cancelBudgetKeypad", type: .button)
        XCTAssertTrue(waitForStableFrame(cancel))
        XCTAssertTrue(cancel.isHittable)
        // 3x Retina pixel-aligned CGRect (maxY - minY) can evaluate 44.0pt as 43.99999999999994.
        XCTAssertGreaterThanOrEqual(cancel.frame.width, 44 - 0.01)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44 - 0.01)
        XCTAssertFalse(app.buttons["deleteBudgetKeypad"].exists, "YHU-8 3B removes delete from budget keypad")
        cancel.tap()
        XCTAssertTrue(waitForDisappearance(keypadAmount))
        shopping.tap()
        XCTAssertTrue(keypadAmount.waitForExistence(timeout: 5))
        wait("keypad_2", type: .button).tap()
        wait("keypad_00", type: .button).tap()
        wait("saveQuickEntry", type: .button).tap()
        XCTAssertTrue(waitForDisappearance(app.descendants(matching: .any)["budgetKeypadAmount"]))
        XCTAssertEqual(shopping.value as? String, "200.00")
    }

    func testAAReceivesOnePersonAndOpensPrefilledEdit() {
        launch("-YubaiBillFixture", "none")
        XCTAssertTrue(app.staticTexts["待收回 · 2 人"].waitForExistence(timeout: 8))
        app.buttons["周 收到"].tap()
        XCTAssertTrue(app.staticTexts["还差 1 人"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["11月23日 收到 · 招行储蓄"].exists)
        wait("billMore", type: .button).tap()
        wait("entryDetailEdit", type: .button).tap()
        XCTAssertTrue(wait("saveQuickEntry", type: .button).exists)
        XCTAssertTrue(waitForDisappearance(app.descendants(matching: .any)["billFloatingCard"]))
    }

    func testReimbursementRecordsAndUndoRestoresPending() {
        launch("-YubaiBillFixture", "reimburse", menu: true)
        XCTAssertTrue(app.buttons["entryDetailEdit"].waitForExistence(timeout: 8))
        wait("billMore", type: .button).tap()
        XCTAssertTrue(app.buttons["报销到账了"].waitForExistence(timeout: 5))
        app.buttons["报销到账了"].tap()
        XCTAssertTrue(app.staticTexts["报销到账了"].waitForExistence(timeout: 5))
        wait("closeBill", type: .button).tap()
        XCTAssertTrue(waitForDisappearance(app.descendants(matching: .any)["billFloatingCard"]))
        wait("undoLastChange", type: .button).tap()
        let original = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "ledgerEntry_", "便利店")).firstMatch
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        original.tap()
        XCTAssertTrue(app.buttons["报销到账了"].waitForExistence(timeout: 5))
    }
}
