import XCTest

/// docs/FIELD-DISPLAY.md walkthrough: a ledger where every enterable field is filled (`-YubaiHomeFixture fields`),
/// one screenshot per screen that shows entered data. Normal states only (light, default text size).
final class FieldDisplayWalkthroughTests: YubaiUITestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = true }
    override func tearDownWithError() throws { app.terminate(); try super.tearDownWithError() }

    private func shot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "fields-" + name; shot.lifetime = .keepAlways; add(shot)
    }
    /// Taps when the control is there; a missing one is reported and the walk goes on, so one run shows every screen it can.
    @discardableResult private func open(_ id: String) -> Bool {
        let target = control(id, in: app)
        guard target.waitForExistence(timeout: 6) else { XCTFail("missing \(id)"); return false }
        tapControl(target, in: app)
        return true
    }

    func testEveryScreenShowsWhatWasEntered() {
        app.launchArguments = ["-YubaiHomeFixture", "fields", "-YubaiTheme", "light", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        XCTAssertTrue(launchApp(app))
        let bills = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "ledgerEntry_")).firstMatch
        XCTAssertTrue(bills.waitForExistence(timeout: 8))
        // Names follow 用途 > 小类 > 大类; a purpose keeps its subcategory on the second line; a 转账 says from → to.
        for name in ["和同事吃饭", "晚餐", "招行储蓄 → 支付宝", "降噪耳机"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.exists, name)
        }
        shot("01-home")
        app.swipeUp(); shot("02-home-scrolled")
        // An imported bill opens its editor with the statement's own 备注 under 用途.
        let imported = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "美团外卖")).firstMatch
        if imported.waitForExistence(timeout: 4) {
            tapControl(imported, in: app)
            XCTAssertTrue(control("entrySourceNote", in: app).waitForExistence(timeout: 5))
            shot("02b-imported-bill-editor")
            dismissEntrySheet(in: app)
        } else { XCTFail("missing 美团外卖") }
        // A 截图记 bill keeps its photo one level down: 更多 → 截图.
        let captured = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "鲜生超市")).firstMatch
        if captured.waitForExistence(timeout: 4) {
            tapControl(captured, in: app)
            if open("entryMorePill"), open("entryMore_截图") {
                XCTAssertTrue(control("receiptPhotoViewer", in: app).waitForExistence(timeout: 5))
                shot("02c-receipt-photo")
                // The full-screen photo sits over the root header region the reveal helper treats as covering it.
                let closePhoto = control("receiptPhotoClose", in: app)
                if closePhoto.waitForExistence(timeout: 5) { closePhoto.tap() }
                XCTAssertTrue(control("receiptPhotoViewer", in: app).waitForNonExistence(timeout: 5))
            } else { XCTFail("no 截图 under 更多") }
            dismissEntrySheet(in: app)
        } else { XCTFail("missing 鲜生超市") }
        app.swipeUp(); shot("03-home-earlier")

        if open("tab_insights") {
            shot("04-overview")
            if open("overviewSegment_资产") {
                shot("05-assets")
                if open("overviewRecoveries") { shot("06-recoveries"); open("BackButton") }
                if open("overviewAccount_招行信用卡") {
                    XCTAssertTrue(control("overviewAccountLimit", in: app).waitForExistence(timeout: 5))
                    shot("07-credit-account"); open("BackButton")
                }
                if open("overviewAccount_招行储蓄") {
                    XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "招行储蓄 → 支付宝")).firstMatch.waitForExistence(timeout: 5))
                    shot("08-bank-account"); open("BackButton")
                }
            }
            open("tab_ledger")
        }
        if open("openSettings"), open("settingsRecurring") {
            shot("09-fixed-flows")
            app.swipeUp(); shot("10-fixed-flows-scrolled")
        }
    }
}
