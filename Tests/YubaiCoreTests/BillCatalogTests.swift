import XCTest
@testable import YubaiCore

final class BillCatalogTests: XCTestCase {
    func day(_ year: Int = 2026, _ month: Int = 11, _ day: Int = 20) -> Date {
        Dates.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
    func ledger() -> Ledger {
        var ledger = Ledger()
        ledger.accounts = [Account(name: "银行卡", balance: 1_000_000, at: day(2026, 1, 1))]
        ledger.cycleAnchor = .calendarMonth; ledger.fixedSavings = 0
        return ledger
    }
    func annual(amount: Int64 = 120_000, due: Date? = nil, since: Date? = nil) -> Plan {
        var plan = Plan(title: "年付", amount: amount, dueDate: due ?? day(2027, 10, 28), frequency: .yearly, category: "订阅")
        plan.yearlyReserveSince = since ?? day()
        return plan
    }
    func estimated(_ ledger: Ledger) -> Plan {
        var plan = Plan(title: "Claude Pro", amount: 14_240, dueDate: day(2026, 11, 28), frequency: .monthly, category: "订阅")
        plan.estimated = true; plan.accountID = ledger.accounts[0].id
        return plan
    }
    func testCatalogContainsAllIconsAndLicenseStrings() {
        XCTAssertEqual(BrandIcons.catalog.count, 301)
        XCTAssertEqual(Set(BrandIcons.catalog.map(\.slug)).count, 301)
        XCTAssertEqual(BrandIcons.licenses.count, 8)
        XCTAssertTrue(BrandIcons.licenses.contains("MIT (Yubai Brand Icon Library)"))
    }
    func testMatcherUsesCatalogKeywordsCaseWidthAndSpecificity() {
        XCTAssertEqual(BrandIcons.match("Claude Pro 每月")?.slug, "claude")
        XCTAssertEqual(BrandIcons.match("ＣＨＡＴＧＰＴ Plus")?.slug, "chatgpt")
        XCTAssertEqual(BrandIcons.match("1Password 年付")?.slug, "1password")
        XCTAssertEqual(BrandIcons.match("腾讯视频会员")?.slug, "tencent-video")
        XCTAssertEqual(BrandIcons.match("Apple Music")?.slug, "apple-music")
    }
    func testCatalogCarriesChineseNamesCategoriesAndRegions() {
        XCTAssertEqual(BrandIcons.categories.count, 9)
        let groups = Set(BrandIcons.categories.map(\.id))
        for icon in BrandIcons.catalog {
            XCTAssertFalse(icon.nameZh.isEmpty, icon.slug)
            XCTAssertTrue(groups.contains(icon.category), icon.slug)
            XCTAssertTrue(["cn", "global"].contains(icon.region), icon.slug)
        }
        XCTAssertEqual(BrandIcons.catalog.filter { $0.region == "cn" }.count, 135)
    }
    func testMatcherReadsTheChineseFullName() {
        XCTAssertEqual(BrandIcons.match("山姆会员商店年费")?.slug, "sams-club")
        XCTAssertEqual(BrandIcons.match("Apple 播客")?.slug, "apple-podcasts")
    }
    func testSearchFindsChineseNamesKeywordsAndCategories() {
        XCTAssertEqual(BrandIcons.search("山姆会员商店").first?.slug, "sams-club")
        XCTAssertEqual(BrandIcons.search("铁路12306").first?.slug, "china-railway")
        XCTAssertEqual(BrandIcons.search("铁路 12306").first?.slug, "china-railway")
        XCTAssertEqual(BrandIcons.search("apple 播客").first?.slug, "apple-podcasts")
        XCTAssertEqual(BrandIcons.search("ＮＥＴＦＬＩＸ").first?.slug, "netflix")
        let banks = BrandIcons.search("银行")
        XCTAssertGreaterThanOrEqual(banks.count, BrandIcons.catalog.filter { $0.category == "finance" }.count)
        XCTAssertTrue(BrandIcons.search("   ").isEmpty)
        // A name that starts with the query ranks before one that only holds it.
        let music = BrandIcons.search("网易").map(\.slug)
        XCTAssertEqual(music.first.map { $0.hasPrefix("netease") }, true)
    }
    func testEverydayIconsAreTilesButNeverBrands() {
        XCTAssertEqual(BrandIcons.life.count, 16)
        XCTAssertTrue(BrandIcons.life.allSatisfy { $0.slug.hasPrefix("life-") && $0.hex?.count == 7 })
        XCTAssertTrue(Set(BrandIcons.life.map(\.slug)).isDisjoint(with: BrandIcons.catalog.map(\.slug)))
        XCTAssertEqual(BrandIcons.tile(for: "三月房租")?.slug, "life-rent")
        XCTAssertEqual(BrandIcons.tile(for: "燃气费")?.slug, "life-gas")
        XCTAssertEqual(BrandIcons.tile(for: "城镇职工养老保险")?.slug, "life-social")
        XCTAssertEqual(BrandIcons.tile(for: "Netflix")?.slug, "netflix")
        // A brand still wins, and 房租 is never a brand, so the butler never reads it as a subscription.
        XCTAssertEqual(BrandIcons.tile(for: "中国移动宽带")?.slug, "china-mobile")
        XCTAssertNil(BrandIcons.match("三月房租"))
        XCTAssertEqual(BrandIcons.icon("life-water")?.shortName, "水费")
        XCTAssertEqual(BrandIcons.icon("bilibili")?.shortName, "哔哩哔哩")
    }
    func testGenericMembershipIsAnEverydayIconButABrandStillWins() {
        for name in ["会员订阅", "会员", "视频会员", "每月订阅"] {
            XCTAssertEqual(BrandIcons.tile(for: name)?.slug, "life-membership", name)
            XCTAssertNil(BrandIcons.match(name), name)
        }
        XCTAssertEqual(BrandIcons.tile(for: "网易云音乐会员")?.slug, "netease-cloud-music")
        XCTAssertEqual(BrandIcons.tile(for: "剪映会员")?.slug, "capcut")
        XCTAssertEqual(BrandIcons.tile(for: "B站大会员")?.slug, "bilibili")
        XCTAssertEqual(BrandIcons.icon("life-membership")?.shortName, "会员订阅")
        XCTAssertEqual(BrandIcons.search("会员", life: true).first?.slug, "life-membership")
        XCTAssertEqual(BrandIcons.search("订阅", life: true).first?.slug, "life-membership")
    }
    /// Every everyday icon ships as a one-path template glyph inside the 24 grid, so the tile tints it like the rest.
    func testEverydayIconsHaveATemplateGlyphInTheAssetCatalog() throws {
        let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/YubaiApp/App/Assets.xcassets")
        for icon in BrandIcons.life {
            let set = assets.appendingPathComponent("Brand-\(icon.slug).imageset")
            let contents = try String(contentsOf: set.appendingPathComponent("Contents.json"), encoding: .utf8)
            XCTAssertTrue(contents.contains("\"\(icon.slug).svg\"") && contents.contains("\"template\""), icon.slug)
            let svg = try String(contentsOf: set.appendingPathComponent("\(icon.slug).svg"), encoding: .utf8)
            let paths = svg.components(separatedBy: " d=\"").dropFirst().map { String($0.prefix { $0 != "\"" }) }
            XCTAssertEqual(paths.count, 1, icon.slug)
            let bounds = try XCTUnwrap(SVGPathParser.boundingBox(of: SVGPathParser.parse(try XCTUnwrap(paths.first))), icon.slug)
            XCTAssertTrue(bounds.minX >= -0.05 && bounds.minY >= -0.05 && bounds.maxX <= 24.05 && bounds.maxY <= 24.05, icon.slug)
        }
    }
    func testSearchPutsEverydayIconsFirstOnlyWhenAsked() {
        XCTAssertEqual(BrandIcons.search("房租", life: true).first?.slug, "life-rent")
        XCTAssertTrue(BrandIcons.search("房租").isEmpty)
        XCTAssertEqual(BrandIcons.search("宽带", life: true).first?.slug, "life-broadband")
    }
    func testMatcherDoesNotUseAnInitialOrMatchLatinFragments() {
        XCTAssertNil(BrandIcons.match("")); XCTAssertNil(BrandIcons.match("房租"))
        XCTAssertNil(BrandIcons.match("capital letters"))
    }
    func testHalfYearlyAndFortnightlyAdvanceFromOriginalDate() {
        XCTAssertEqual(Frequency.halfYearly.advance(day(2026, 8, 31), by: 1), day(2027, 2, 28))
        XCTAssertEqual(Frequency.halfYearly.advance(day(2026, 8, 31), by: 2), day(2027, 8, 31))
        XCTAssertEqual(Frequency.fortnightly.advance(day(2026, 12, 25), by: 1), day(2027, 1, 8))
    }
    func testNewCyclesSupportFiniteSchedulesSkipsAndMoves() throws {
        for frequency in [Frequency.halfYearly, .fortnightly] {
            var ledger = ledger()
            var plan = Plan(title: frequency.label, amount: 100, dueDate: day(), frequency: frequency)
            plan.installments = 3; plan.skippedOccurrences = [frequency.advance(day(), by: 1)]; ledger.plans = [plan]
            let last = frequency.advance(day(), by: 2)
            XCTAssertEqual(plan.occurrenceIndex(on: last), 2)
            XCTAssertNil(plan.occurrenceIndex(on: frequency.advance(day(), by: 3)))
            try FixedFlows.moveOccurrence(planID: plan.id, occurrence: last, to: Dates.addDays(1, to: last), in: &ledger, now: day())
            XCTAssertNil(ledger.plans[0].occurrenceIndex(on: last))
            XCTAssertEqual(ledger.plans[0].occurrenceIndex(on: Dates.addDays(1, to: last)), 2)
            let rows = Finance.occurrences(in: ledger, now: day(), days: 400)
            XCTAssertEqual(rows.count, 2)
        }
    }
    func testOldPlanAndPreferencesDecodeWithDefaults() throws {
        let plan = Plan(title: "旧房租", amount: 300_000, dueDate: day(), frequency: .monthly)
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(plan)) as? [String: Any])
        json.removeValue(forKey: "currency"); json.removeValue(forKey: "yearlyReserveSince")
        let old = try decoder.decode(Plan.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.frequency, .monthly)
        XCTAssertNil(old.yearlyReserveSince)
        let preferences = try decoder.decode(Preferences.self, from: encoder.encode(Preferences()))
        XCTAssertNotEqual(preferences.yearlyBillsSetAside, false)
        json.removeValue(forKey: "frequency")
        XCTAssertEqual(try decoder.decode(Plan.self, from: JSONSerialization.data(withJSONObject: json)).frequency, .once)
    }
    func testActualPaymentBecomesTheEstimateAndUnlinkRestoresIt() throws {
        var ledger = ledger(); let due = day(2026, 11, 28); ledger.plans = [estimated(ledger)]
        let id = ledger.plans[0].id
        let entry = Entry(date: due, amount: 14_550, accountID: ledger.accounts[0].id, title: "Claude Pro", category: "订阅")
        ledger.entries = [entry]
        try FixedFlows.markPaid(planID: id, occurrence: due, with: entry.id, in: &ledger)
        XCTAssertEqual(FixedFlows.expectedAmount(planID: id, in: ledger, now: day(2026, 12, 1)), 14_550)
        try FixedFlows.unlink(entryID: entry.id, in: &ledger)
        XCTAssertEqual(FixedFlows.expectedAmount(planID: id, in: ledger, now: day(2026, 12, 1)), 14_240)
    }
    // MARK: Ledgers from builds that had currencies

    /// A ledger JSON as the build with currencies wrote it: a USD plan at a fixed rate, a JPY entry,
    /// a stopped USD subscription, a main currency and the synced-rate fields.
    func legacyCurrencyLedgerJSON() throws -> Data {
        var ledger = ledger()
        let account = ledger.accounts[0].id
        var plan = Plan(title: "Claude Pro", amount: 2_000, dueDate: day(2026, 11, 28), frequency: .monthly, category: "订阅")
        plan.accountID = account
        var stopped = Plan(title: "Netflix", amount: 1_549, dueDate: day(2026, 11, 2), frequency: .monthly, category: "订阅")
        stopped.active = false
        ledger.plans = [plan, Plan(title: "房租", amount: 300_000, dueDate: day(2026, 12, 1), frequency: .monthly)]
        ledger.stoppedSubscriptions = [StoppedSubscription(plan: stopped, stoppedAt: day())]
        ledger.entries = [Entry(date: day(), amount: 2_017, accountID: account, title: "一兰拉面", category: "餐饮")]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ledger)) as? [String: Any])
        var plans = try XCTUnwrap(json["plans"] as? [[String: Any]])
        plans[0]["currency"] = "USD"; plans[1]["currency"] = "CNY"; json["plans"] = plans
        var subscriptions = try XCTUnwrap(json["stoppedSubscriptions"] as? [[String: Any]])
        var stoppedPlan = try XCTUnwrap(subscriptions[0]["plan"] as? [String: Any])
        stoppedPlan["currency"] = "USD"; subscriptions[0]["plan"] = stoppedPlan; json["stoppedSubscriptions"] = subscriptions
        var entries = try XCTUnwrap(json["entries"] as? [[String: Any]])
        entries[0]["originalCurrency"] = "JPY"; entries[0]["originalAmount"] = 42_800
        entries[0]["exchangeRate"] = ["cnyPerUnit": 0.0471, "date": 0, "manual": false]
        json["entries"] = entries
        var preferences = try XCTUnwrap(json["preferences"] as? [String: Any])
        preferences["billExchangeRates"] = [["currency": "USD", "cnyPerUnit": 7.12, "updatedAt": 0]]
        preferences["lastBillCurrency"] = "USD"; preferences["mainCurrency"] = "USD"; preferences["autoRateSync"] = false
        preferences["syncedRates"] = ["date": 0, "fetchedAt": 0, "cnyPerUnit": ["USD": 7.1]]
        json["preferences"] = preferences
        return try JSONSerialization.data(withJSONObject: json)
    }
    func testLegacyForeignPlanBecomesAnEstimatedCNYPlanAtItsFixedRate() throws {
        let ledger = try JSONDecoder().decode(Ledger.self, from: legacyCurrencyLedgerJSON())
        try ledger.validate()
        XCTAssertEqual(ledger.plans[0].amount, 14_240); XCTAssertTrue(ledger.plans[0].estimated)
        XCTAssertEqual(ledger.plans[1].amount, 300_000); XCTAssertFalse(ledger.plans[1].estimated)
        XCTAssertEqual(ledger.stoppedSubscriptions[0].plan.amount, 11_029); XCTAssertTrue(ledger.stoppedSubscriptions[0].plan.estimated)
        XCTAssertEqual(ledger.entries[0].amount, 2_017)
        XCTAssertEqual(Finance.funds(ledger, now: day()).committed, 14_240)
    }
    func testLegacyCurrencyFieldsAreDroppedOnTheNextSave() throws {
        let decoded = try JSONDecoder().decode(Ledger.self, from: legacyCurrencyLedgerJSON())
        let saved = try JSONEncoder().encode(decoded)
        let text = try XCTUnwrap(String(data: saved, encoding: .utf8))
        for key in ["currency", "originalCurrency", "originalAmount", "exchangeRate", "billExchangeRates", "lastBillCurrency", "mainCurrency", "autoRateSync", "syncedRates"] {
            XCTAssertFalse(text.contains("\"\(key)\""), key)
        }
        // Read again, nothing converts twice.
        let again = try JSONDecoder().decode(Ledger.self, from: saved)
        XCTAssertEqual(again, decoded); XCTAssertEqual(again.plans[0].amount, 14_240)
    }
    func testLegacyForeignPlanWithoutARateKeepsItsNumberAsAnEstimate() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: legacyCurrencyLedgerJSON()) as? [String: Any])
        var preferences = try XCTUnwrap(json["preferences"] as? [String: Any])
        preferences.removeValue(forKey: "billExchangeRates"); json["preferences"] = preferences
        let ledger = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(ledger.plans[0].amount, 2_000); XCTAssertTrue(ledger.plans[0].estimated)
        try ledger.validate()
    }
    func testLegacyForeignAutoPayPlanStaysFixed() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: legacyCurrencyLedgerJSON()) as? [String: Any])
        var plans = try XCTUnwrap(json["plans"] as? [[String: Any]])
        plans[0]["autoPay"] = true; plans[0]["autoPaySince"] = plans[0]["dueDate"]; json["plans"] = plans
        let ledger = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(ledger.plans[0].amount, 14_240); XCTAssertFalse(ledger.plans[0].estimated); XCTAssertTrue(ledger.plans[0].autoPay)
        try ledger.validate()
    }
    func testLegacyPlanCopiesInImportUndoAndPendingChangesConvertToo() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: legacyCurrencyLedgerJSON()) as? [String: Any])
        let plans = try XCTUnwrap(json["plans"] as? [[String: Any]])
        let batch = ImportBatch(filename: "a.csv", importedCount: 0, duplicateCount: 0, skippedCount: 0)
        var batchJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(batch)) as? [String: Any])
        let undo = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ImportUndo(updatedAt: day()))) as? [String: Any])
        var undoJSON = undo; undoJSON["plans"] = [plans[0]]; batchJSON["undo"] = undoJSON
        json["imports"] = [batchJSON]
        let change = ChangeSet(source: "AI", reason: "加上账单", items: [.addPlan(Plan(title: "x", amount: 1, dueDate: day(), frequency: .monthly))])
        var changeJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(change)) as? [String: Any])
        changeJSON["items"] = [["addPlan": ["_0": plans[0]]]]
        json["pendingChanges"] = [changeJSON]
        let ledger = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(ledger.imports[0].undo?.plans?.first?.amount, 14_240)
        guard case .addPlan(let pending)? = ledger.pendingChanges.first?.items.first else { return XCTFail("pending plan lost") }
        XCTAssertEqual(pending.amount, 14_240); XCTAssertTrue(pending.estimated)
    }
    func testLegacyPlansThatWouldPassTheSafeTotalKeepTheirNumbers() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: legacyCurrencyLedgerJSON()) as? [String: Any])
        var plans = try XCTUnwrap(json["plans"] as? [[String: Any]])
        plans[0]["amount"] = Money.limit / 2; json["plans"] = plans
        let ledger = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(ledger.plans[0].amount, Money.limit / 2)
        try ledger.validate()
    }
    func testFullYearHasNoMonthlyDeductionAcrossMonths() {
        var value = ledger(); value.plans = [annual()]
        for date in [day(), day(2027, 1, 1)] { XCTAssertEqual(Finance.spendableBreakdown(value, now: date).billsRest, 0) }
    }
    func testNearTermYearlyBillDoesNotCatchUpBeforeDuePeriod() {
        var value = ledger(); value.plans = [annual(amount: 10_001, due: day(2027, 1, 28))]
        XCTAssertEqual(Finance.funds(value, now: day()).committed, 0)
        XCTAssertEqual(Finance.funds(value, now: day(2026, 12, 1)).committed, 0)
        XCTAssertEqual(Finance.funds(value, now: day(2027, 1, 1)).committed, 10_001)
    }
    func testDueMonthDeductsOnlyTheAnnualBill() {
        var value = ledger(); value.plans = [annual(due: day(2026, 12, 28))]
        let f = Finance.funds(value, now: day(2026, 12, 1))
        XCTAssertEqual(f.committed, 120_000); XCTAssertEqual(f.spendable.rawR, f.cash - 120_000)
    }
    func testPaydayCycleContainingAnnualDueDeductsOnlyFullBill() {
        var value = ledger(); value.cycleAnchor = .payday
        let salary = Plan(title: "工资", amount: 800_000, dueDate: day(2026, 11, 10), frequency: .monthly, inflow: true, category: "工资", nature: .income)
        value.plans = [salary, annual(due: day(2026, 12, 5))]
        XCTAssertEqual(Finance.funds(value, now: day()).committed, 120_000)
    }
    func testPaidYearlyBillDoesNotStartReservingForNextYear() throws {
        var value = ledger(); var plan = annual(due: day(2026, 12, 28)); plan.accountID = value.accounts[0].id; value.plans = [plan]
        try FixedFlows.settle(planID: plan.id, occurrence: plan.dueDate, in: value, now: plan.dueDate).apply(to: &value)
        XCTAssertEqual(Finance.funds(value, now: day(2026, 12, 29)).committed, 0)
        XCTAssertEqual(Finance.funds(value, now: day(2027, 1, 1)).committed, 0)
    }
    func testLegacySetAsidePreferenceDecodesButNoLongerChangesNumbers() throws {
        var value = ledger(); value.plans = [annual()]
        let before = Finance.spendableBreakdown(value, now: day())
        value.preferences.yearlyBillsSetAside = false
        let decoded = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(decoded.preferences.yearlyBillsSetAside, false)
        XCTAssertEqual(Finance.spendableBreakdown(decoded, now: day()), before)
        value.preferences.yearlyBillsSetAside = true
        XCTAssertEqual(Finance.spendableBreakdown(value, now: day()), before)
    }
    func testStoppedSkippedAndIncomeYearlyBillsDoNotCreateHeadups() {
        var value = ledger(); var stopped = annual(); stopped.stoppedAt = day(); stopped.endDate = day()
        var skipped = annual(); skipped.skippedOccurrences = [skipped.dueDate]
        var income = annual(); income.inflow = true; income.nature = .income
        value.plans = [stopped, skipped, income]
        XCTAssertTrue(HomeButler.billHeadsUps(value, now: day()).isEmpty)
    }
    func testSpendableFormulaHasNoAnnualEnvelopeRow() {
        var value = ledger(); value.plans = [annual()]
        let f = Finance.formula(value, now: day())
        XCTAssertEqual(f.rows.map(\.kind), [.balance]); XCTAssertEqual(f.rawR, Finance.funds(value, now: day()).cash)
    }
    func testYearlyKeepExpiresForNextYearWhileMonthlyKeepPersists() throws {
        var ledger = ledger(); var plan = annual(due: day(2026, 11, 27)); ledger.plans = [plan]
        let renewal = try XCTUnwrap(HomeButler.renewals(ledger, now: day()).first)
        HomeButler.answer(renewal.id, in: &ledger, now: day())
        XCTAssertTrue(HomeButler.renewals(ledger, now: day()).isEmpty)
        plan.skippedOccurrences = [plan.dueDate]; ledger.plans = [plan]
        XCTAssertEqual(HomeButler.renewals(ledger, now: day(2027, 11, 20)).count, 1)
    }
    func testCreditPaymentDayClampsAndOldAccountsDecode() throws {
        XCTAssertEqual(CreditPaymentDate.next(day: 31, now: day(2027, 2, 1)), day(2027, 2, 28))
        XCTAssertEqual(CreditPaymentDate.next(day: 5, now: day(2026, 11, 20)), day(2026, 12, 5))
        let account = Account(name: "旧账户")
        XCTAssertNil(try JSONDecoder().decode(Account.self, from: JSONEncoder().encode(account)).creditPaymentDay)
    }
    func testMatchedPaymentPreviewReleasesReservationWithoutChargingCashAgain() throws {
        var ledger = ledger(); var plan = Plan(title: "话费", amount: 16_000, dueDate: day(), frequency: .monthly)
        plan.accountID = ledger.accounts[0].id; ledger.plans = [plan]
        let entry = Entry(date: day(), amount: 15_800, accountID: ledger.accounts[0].id, title: "话费")
        ledger.entries = [entry, Entry(date: day(), amount: 100_000, nature: .income, accountID: ledger.accounts[0].id, title: "已到账收入")]
        let before = Finance.funds(ledger, now: day()).available
        let preview = FixedFlows.availableAfterPayment(planID: plan.id, occurrence: day(), amount: entry.amount, matchedEntryID: entry.id, in: ledger, now: day())
        XCTAssertEqual(preview, before + 16_000)
        try FixedFlows.markPaid(planID: plan.id, occurrence: day(), with: entry.id, in: &ledger)
        XCTAssertEqual(preview, Finance.funds(ledger, now: day()).available)
        XCTAssertEqual(ledger.entries.count, 2)
    }
    func testNewPaymentPreviewMatchesActualAnnualSettlement() throws {
        var ledger = ledger(); var plan = annual(due: day()); plan.accountID = ledger.accounts[0].id; ledger.plans = [plan]
        ledger.entries = [Entry(date: day(), amount: 1_000_000, nature: .income, accountID: ledger.accounts[0].id, title: "已到账收入")]
        let preview = FixedFlows.availableAfterPayment(planID: plan.id, occurrence: day(), amount: 110_000, in: ledger, now: day())
        let change = try FixedFlows.confirmPayment(planID: plan.id, occurrence: day(), amount: 110_000, in: ledger, now: day())
        try change.apply(to: &ledger)
        XCTAssertEqual(preview, Finance.funds(ledger, now: day()).available)
        XCTAssertEqual(preview, 1_890_000)
        XCTAssertEqual(Finance.funds(ledger, now: day()).committed, 0)
        XCTAssertEqual(FixedFlows.month(containing: day(), in: ledger, asOf: day()).occurrences.first?.state, .paid)
    }
    func testMonthlyDayEditKeeps31AcrossShortMonth() throws {
        var ledger = ledger()
        let plan = Plan(title: "房租", amount: 100, dueDate: day(2027, 2, 27), frequency: .monthly)
        ledger.plans = [plan]
        let change = try FixedFlows.update(planID: plan.id, title: plan.title, amount: 100, frequency: .monthly, date: day(2027, 2, 28),
                                           accountID: nil, category: plan.category, installments: nil, autoPay: false, estimated: false,
                                           in: ledger, now: day(2027, 2, 1), monthlyDay: 31)
        try change.apply(to: &ledger)
        XCTAssertEqual(ledger.plans[0].scheduledDate(at: 0), day(2027, 2, 28))
        XCTAssertEqual(ledger.plans[0].scheduledDate(at: 1), day(2027, 3, 31))
    }
}
