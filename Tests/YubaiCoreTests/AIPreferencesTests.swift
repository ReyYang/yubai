import XCTest
@testable import YubaiCore

final class AIPreferencesTests: XCTestCase {
    let now = FutureLedgerFixture.now
    func d(_ text: String) -> Date { FutureLedgerFixture.d(text) }
    func testAITogglesDefaultToMasterSwitchAndPersistIndependentOptOuts() throws {
        var preferences = Preferences()
        XCTAssertTrue(AIFeature.allCases.allSatisfy { !preferences.isAIEnabled(for: $0) })
        preferences.cloudAIEnabled = true
        XCTAssertFalse(preferences.isAIEnabled(for: .butlerSuggestions))
        preferences.setAIEnabled(true, for: .butlerSuggestions)
        XCTAssertTrue(AIFeature.allCases.allSatisfy { preferences.isAIEnabled(for: $0) })
        for feature in AIFeature.allCases {
            var individual = preferences; individual.setAIEnabled(false, for: feature)
            XCTAssertFalse(individual.isAIEnabled(for: feature))
            XCTAssertTrue(AIFeature.allCases.filter { $0 != feature }.allSatisfy { individual.isAIEnabled(for: $0) })
            let decoded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(individual))
            XCTAssertEqual(individual, decoded)
            individual.cloudAIEnabled = false; individual.cloudAIEnabled = true
            XCTAssertFalse(individual.isAIEnabled(for: feature))
            individual.setAIEnabled(true, for: feature); XCTAssertEqual(individual, preferences)
        }
        preferences.setAIEnabled(false, for: .answers)
        XCTAssertNil(CloudBackend.configured(preferences: preferences, feature: .answers, environment: [:]))
    }
    func testNewFalseFlagsAndEmptyCollectionsAreOmitted() throws {
        var ledger = FutureLedgerFixture.ledger()
        ledger.reservePaybacks = []; ledger.repeatPreferences = []
        ledger.preferences.weeklyAutoBackup = false; ledger.preferences.aiAnswersDisabled = false
        var plan = Plan(title: "电费", amount: 1000, dueDate: now); plan.occurrenceDateOverrides = [:]
        ledger.plans = [plan]
        let data = try JSONEncoder().encode(ledger), text = try XCTUnwrap(String(data: data, encoding: .utf8))
        for key in ["reservePaybacks", "repeatPreferences", "occurrenceDateOverrides", "weeklyAutoBackup", "aiAnswersDisabled"] {
            XCTAssertFalse(text.contains("\"" + key + "\""), key)
        }
    }
    func testSchema4ArchiveWithoutNewKeysRetainsOldBehavior() throws {
        let original = LedgerFixture.ledger()
        let bytes = try JSONEncoder().encode(original)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        for key in ["reservePaybacks", "repeatPreferences"] { json.removeValue(forKey: key) }
        var preferences = try XCTUnwrap(json["preferences"] as? [String: Any])
        for key in ["weeklyAutoBackup", "aiImportClassificationDisabled", "aiAnswersDisabled", "aiWeeklyReviewDisabled", "aiReceiptRecognitionDisabled"] { preferences.removeValue(forKey: key) }
        json["preferences"] = preferences
        let decoded = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.schema, 4); XCTAssertEqual(decoded, original)
        XCTAssertEqual(Finance.funds(decoded, now: now), Finance.funds(original, now: now))
        XCTAssertEqual(Reserve.overview(decoded, now: now), Reserve.overview(original, now: now))
        XCTAssertEqual(Finance.spendableBreakdown(decoded, now: now), Finance.spendableBreakdown(original, now: now))
    }
    func testWeeklyBackupDueAtSevenDaysAndBookkeepingIsMonotonic() {
        var preferences = Preferences()
        XCTAssertFalse(LedgerBackup.isAutoBackupDue(preferences, now: now))
        preferences.weeklyAutoBackup = true; XCTAssertTrue(LedgerBackup.isAutoBackupDue(preferences, now: now))
        LedgerBackup.recordDone(in: &preferences, now: now)
        XCTAssertFalse(LedgerBackup.isAutoBackupDue(preferences, now: Dates.addDays(7, to: now).addingTimeInterval(-1)))
        XCTAssertTrue(LedgerBackup.isAutoBackupDue(preferences, now: Dates.addDays(7, to: now)))
        LedgerBackup.recordDone(in: &preferences, now: now.addingTimeInterval(-1)); XCTAssertEqual(preferences.lastBackupAt, now)
        preferences.weeklyAutoBackup = nil; XCTAssertFalse(LedgerBackup.isAutoBackupDue(preferences, now: Dates.addDays(20, to: now)))
    }
    func testCSVHasBOMChineseHeaderExactCentsAndEscapedOriginalText() throws {
        var ledger = FutureLedgerFixture.ledger()
        var row = FutureLedgerFixture.entry(ledger, date: "2026-11-20", amount: 100, title: "商店,\"甲\"")
        row.note = "第一行\n第二行"; ledger.entries = [row]
        ledger.entries.append(FutureLedgerFixture.entry(ledger, date: "2026-12-20", amount: 1, nature: .income))
        var deleted = row; deleted.id = UUID(); deleted.deletedAt = now; ledger.entries.append(deleted)
        let csv = LedgerBackup.entriesCSV(ledger)
        XCTAssertTrue(csv.starts(with: [0xef, 0xbb, 0xbf]))
        let table = try CSV.parse(CSV.decode(csv))
        XCTAssertEqual(table.count, 3); XCTAssertEqual(table[0][0], "日期")
        XCTAssertEqual(table[1][1], "1.00"); XCTAssertEqual(table[2][1], "0.01")
        XCTAssertEqual(table[1][3], row.title); XCTAssertEqual(table[1][8], row.note)
        XCTAssertEqual(try CSV.parse(CSV.decode(LedgerBackup.entriesCSV(FutureLedgerFixture.ledger()))).count, 1)
    }
    func testPrincipleHoursThresholdStrictnessSpecificityAndFallback() {
        let principles = ["超过 2,000 等 48 小时", "超过 5,000 元等 7 天", "想克制一点"]
        XCTAssertEqual(Wishlist.cooldown(fromPrinciples: principles).map(\.hours), [168, 48])
        XCTAssertEqual(Wishlist.cooldownHours(amount: 200_001, fromPrinciples: principles), 48)
        XCTAssertEqual(Wishlist.cooldownHours(amount: 200_000, fromPrinciples: principles), 168)
        XCTAssertEqual(Wishlist.cooldownHours(amount: 500_001, fromPrinciples: principles), 168)
        XCTAssertEqual(Wishlist.cooldownHours(amount: 10_000, fromPrinciples: principles), 0)
        XCTAssertEqual(Wishlist.cooldownHours(amount: 20_000, fromPrinciples: []), 72)
        XCTAssertEqual(Wishlist.cooldownHours(amount: -1, fromPrinciples: principles), 0)
        XCTAssertTrue(Wishlist.cooldown(fromPrinciples: ["超过 -1 等 48 小时", "超过 0 等 1 天", "超过 200 等 0 小时", "超过 1 等 999999 天"]).isEmpty)
    }
    func testWishlistAddActuallyUsesHourPrinciple() throws {
        var ledger = FutureLedgerFixture.ledger(); ledger.profile.principles = ["超过 2,000 等 48 小时"]
        let verdict = SubmittedPurchaseVerdict(verdict: .wait, reason: "先等等", need: .want, boundReason: "")
        let wish = try Wishlist.add(fromVerdict: verdict, title: "大衣", amount: 240_000, in: &ledger, now: now)
        XCTAssertEqual(wish.coolUntil, now.addingTimeInterval(48 * 3600))
        XCTAssertTrue(Wishlist.cooldownDue(ledger, now: now.addingTimeInterval(48 * 3600 - 1)).isEmpty)
        XCTAssertEqual(Wishlist.cooldownDue(ledger, now: now.addingTimeInterval(48 * 3600)).count, 1)
    }
    func testManualRepeatsCRUDAndThirtyDaySuggestionChips() throws {
        var ledger = frequentLedger(purpose: "午饭", amount: 2_500)
        let extraAccount = Account(name: "现金", kind: .cash, at: now)
        ledger.accounts.append(extraAccount)
        let foodSub = try XCTUnwrap(ledger.categories.first { $0.name == "餐饮" }?.subcategories.first)
        let transportSub = try XCTUnwrap(ledger.categories.first { $0.name == "交通" }?.subcategories.first)

        // Decision 2A: repeats stays empty until manually added; 30-day history surfaces only as suggestions.
        XCTAssertTrue(EntryHistory.repeats(in: ledger, now: now, limit: 10).isEmpty)
        let suggested = EntryHistory.suggestedRepeats(in: ledger, now: now)
        XCTAssertEqual(suggested.map(\.purpose), ["午饭"])
        XCTAssertEqual(suggested.first?.amount, 2_500)

        // Adding a manual repeat with full metadata puts it at the top and filters it out of suggestions.
        try EntryHistory.addRepeat(purpose: "午饭", amount: 2_500, category: "餐饮", subcategory: foodSub,
                                   accountID: ledger.accounts[0].id, in: &ledger, now: now)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: now).count, 1)
        XCTAssertTrue(EntryHistory.suggestedRepeats(in: ledger, now: now).isEmpty)

        // Adding a second manual item inserts at index 0; adding an exact duplicate moves it to top without duplicating.
        try EntryHistory.addRepeat(purpose: "咖啡", amount: 1_800, category: "餐饮", subcategory: nil,
                                   accountID: extraAccount.id, in: &ledger, now: now)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: now).map(\.purpose), ["咖啡", "午饭"])
        try EntryHistory.addRepeat(purpose: "午饭", amount: 2_500, category: "餐饮", subcategory: foodSub,
                                   accountID: ledger.accounts[0].id, in: &ledger, now: now)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: now).map(\.purpose), ["午饭", "咖啡"])

        // Editing in-place preserves ID and list index.
        let editedID = try XCTUnwrap(EntryHistory.repeats(in: ledger, now: now).last?.id)
        try EntryHistory.updateRepeat(id: editedID, purpose: "地铁通勤", amount: 600, category: "交通",
                                      subcategory: transportSub, accountID: extraAccount.id, in: &ledger)
        let afterEdit = EntryHistory.repeats(in: ledger, now: now)
        XCTAssertEqual(afterEdit.map(\.id).last, editedID)
        XCTAssertEqual(afterEdit.last?.purpose, "地铁通勤")
        XCTAssertEqual(afterEdit.last?.amount, 600)
        XCTAssertEqual(afterEdit.last?.category, "交通")
        XCTAssertEqual(afterEdit.last?.subcategory, transportSub)
        XCTAssertEqual(afterEdit.last?.accountID, extraAccount.id)

        // Invalid category / subcategory / archived account fail atomically.
        let beforeInvalid = ledger
        XCTAssertThrowsError(try EntryHistory.updateRepeat(id: editedID, purpose: "地铁", amount: 600, category: "不存在", subcategory: nil, accountID: extraAccount.id, in: &ledger))
        XCTAssertThrowsError(try EntryHistory.updateRepeat(id: editedID, purpose: "地铁", amount: 600, category: "交通", subcategory: foodSub, accountID: extraAccount.id, in: &ledger))
        XCTAssertThrowsError(try EntryHistory.updateRepeat(id: "missing-id", purpose: "地铁", amount: 600, category: "交通", subcategory: nil, accountID: extraAccount.id, in: &ledger))
        XCTAssertEqual(ledger, beforeInvalid)

        // Removing a manual repeat deletes it permanently (no hidden graveyard) and never auto-resurfaces it into repeats.
        let lunchID = try XCTUnwrap(afterEdit.first?.id)
        try EntryHistory.removeRepeat(id: lunchID, in: &ledger)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: now).map(\.id), [editedID])
        XCTAssertTrue(EntryHistory.hiddenRepeats(in: ledger, now: now).isEmpty)
        XCTAssertEqual(EntryHistory.suggestedRepeats(in: ledger, now: now).map(\.purpose), ["午饭"])
        try ledger.validate()
    }
    func testPinReorderAndUnpinManualRepeatsPersistAndInvalidateCache() throws {
        var ledger = FutureLedgerFixture.ledger()
        for name in ["午饭", "地铁", "咖啡"] {
            for day in ["2026-11-18", "2026-11-19"] {
                var entry = FutureLedgerFixture.entry(ledger, date: day, title: name); entry.recordedAt = entry.date
                ledger.entries.append(entry)
            }
        }
        let suggested = EntryHistory.suggestedRepeats(in: ledger, now: now, limit: 10)
        XCTAssertEqual(suggested.count, 3)
        XCTAssertTrue(EntryHistory.repeats(in: ledger, now: now, limit: 10).isEmpty)
        _ = Finance.funds(ledger, now: now)
        try EntryHistory.setPinned(suggested[1], pinned: true, in: &ledger)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: now).first?.id, suggested[1].id)
        try EntryHistory.setHidden(suggested[0], hidden: true, in: &ledger)
        XCTAssertFalse(EntryHistory.repeats(in: ledger, now: now).contains { $0.id == suggested[0].id })
        try EntryHistory.reorder([suggested[2], suggested[1]], in: &ledger)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: now).map(\.id), [suggested[2].id, suggested[1].id])
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: d("2027-01-01")).map(\.id), [suggested[2].id, suggested[1].id])
        XCTAssertEqual(try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger)), ledger)
        try EntryHistory.setPinned(suggested[2], pinned: false, in: &ledger)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: d("2027-01-01")).map(\.id), [suggested[1].id])
        let before = ledger
        XCTAssertThrowsError(try EntryHistory.reorder([suggested[1], suggested[1]], in: &ledger)); XCTAssertEqual(ledger, before)
        XCTAssertTrue(EntryHistory.repeats(in: ledger, now: now, limit: 0).isEmpty)
    }
    func testHiddenRepeatSnapshotSurvivesWindowAndUnhidesAsPinned() throws {
        var ledger = frequentLedger()
        let item = try XCTUnwrap(EntryHistory.suggestedRepeats(in: ledger, now: now).first)
        try EntryHistory.setHidden(item, hidden: true, in: &ledger)
        XCTAssertNil(ledger.repeatPreferences?.first?.pinned)
        XCTAssertEqual(ledger.repeatPreferences?.first?.snapshot, item)
        XCTAssertTrue(EntryHistory.repeats(in: ledger, now: now).isEmpty)
        let later = Dates.addDays(31, to: now)
        let decoded = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(decoded.schema, 4); XCTAssertEqual(decoded, ledger); try decoded.validate()
        ledger = decoded
        let hidden = try XCTUnwrap(EntryHistory.hiddenRepeats(in: ledger, now: later).first)
        XCTAssertEqual(hidden.entry, item); XCTAssertEqual(hidden.purpose, item.purpose); XCTAssertEqual(hidden.amount, item.amount)
        try EntryHistory.setHidden(item, hidden: false, in: &ledger)
        XCTAssertTrue(EntryHistory.hiddenRepeats(in: ledger, now: later).isEmpty)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: later), [item])
        XCTAssertEqual(ledger.repeatPreferences?.first?.pinned, item)
        XCTAssertNil(ledger.repeatPreferences?.first?.snapshot)
        try EntryHistory.setPinned(item, pinned: false, in: &ledger)
        XCTAssertTrue(EntryHistory.repeats(in: ledger, now: later).isEmpty); XCTAssertNil(ledger.repeatPreferences)
    }
    func testHiddenListingPrefersSnapshotThenLiveAutomaticRepeat() throws {
        var ledger = frequentLedger()
        let item = try XCTUnwrap(EntryHistory.suggestedRepeats(in: ledger, now: now).first)
        try EntryHistory.setPinned(item, pinned: true, in: &ledger)
        XCTAssertNil(ledger.repeatPreferences?.first?.snapshot)
        try EntryHistory.setHidden(item, hidden: true, in: &ledger)
        let account = Account(name: "现金", kind: .cash, at: now); ledger.accounts.append(account)
        ledger.entries[1].accountID = account.id
        XCTAssertEqual(EntryHistory.hiddenRepeats(in: ledger, now: now).first?.entry, item)
        ledger.repeatPreferences?[0].snapshot = nil
        var live = item; live.accountID = account.id
        XCTAssertEqual(EntryHistory.hiddenRepeats(in: ledger, now: now).first?.entry, live)
        try EntryHistory.unhide(item.id, in: &ledger, now: now)
        XCTAssertEqual(EntryHistory.repeats(in: ledger, now: now), [live])
        XCTAssertEqual(ledger.repeatPreferences?.first?.pinned, live)
    }
    func testLegacyHiddenRepeatDecodesAndFallsBackToUTF8NameAndAmount() throws {
        var ledger = frequentLedger(purpose: "午饭:🍜", amount: 1234)
        let item = try XCTUnwrap(EntryHistory.suggestedRepeats(in: ledger, now: now).first)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ledger)) as? [String: Any])
        json["repeatPreferences"] = [["id": item.id, "hidden": true]]
        ledger = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(ledger.schema, 4); XCTAssertNil(ledger.repeatPreferences?.first?.snapshot); try ledger.validate()
        XCTAssertEqual(EntryHistory.hiddenRepeats(in: ledger, now: now).first?.entry, item)
        let later = Dates.addDays(31, to: now)
        let hidden = try XCTUnwrap(EntryHistory.hiddenRepeats(in: ledger, now: later).first)
        XCTAssertNil(hidden.entry); XCTAssertEqual(hidden.purpose, "午饭:🍜"); XCTAssertEqual(hidden.amount, 1234)
        XCTAssertEqual(Money.text(try XCTUnwrap(hidden.amount), currency: false), "12.34")
        let encoded = try JSONEncoder().encode(ledger)
        XCTAssertFalse(try XCTUnwrap(String(data: encoded, encoding: .utf8)).contains("\"snapshot\""))
        XCTAssertEqual(try JSONDecoder().decode(Ledger.self, from: encoded), ledger)
        try EntryHistory.unhide(item.id, in: &ledger, now: later)
        XCTAssertNil(ledger.repeatPreferences); XCTAssertTrue(EntryHistory.repeats(in: ledger, now: later).isEmpty)
    }
    func testLegacyHiddenDisplayRejectsMalformedIDsWithoutInventingEntries() {
        var ledger = FutureLedgerFixture.ledger()
        let ids = ["old-id", "999999999999999999999999:x:1:餐饮", "3:午饭:1000:餐饮", "1:午:1000:餐饮",
                   "6:午饭:0:餐饮", "6:午饭:-1:餐饮", "6:午饭:1.00:餐饮", "6:午饭:1000", "6:午饭:1000:",
                   "6:午饭:\(Money.limit + 1):餐饮"]
        ledger.repeatPreferences = ids.map { RepeatPreference(id: $0, hidden: true) }
        let hidden = EntryHistory.hiddenRepeats(in: ledger, now: now)
        XCTAssertEqual(hidden.map(\.id), ids)
        XCTAssertTrue(hidden.allSatisfy { $0.entry == nil && $0.purpose == nil && $0.amount == nil })
    }
    func testHiddenSnapshotsValidateTheSameContentAsPinnedRows() throws {
        var ledger = frequentLedger()
        let item = try XCTUnwrap(EntryHistory.suggestedRepeats(in: ledger, now: now).first)
        var wrongID = item; wrongID.id = "wrong"
        var empty = item; empty.purpose = ""
        var long = item; long.purpose = String(repeating: "字", count: 4001)
        var zero = item; zero.amount = 0
        var negative = item; negative.amount = -1
        var excessive = item; excessive.amount = Money.limit + 1
        for invalid in [wrongID, empty, long, zero, negative, excessive] {
            ledger.repeatPreferences = [RepeatPreference(id: item.id, hidden: true, snapshot: invalid)]
            XCTAssertThrowsError(try ledger.validate())
            ledger.repeatPreferences = [RepeatPreference(id: item.id, pinned: invalid)]
            XCTAssertThrowsError(try ledger.validate())
        }
        ledger.repeatPreferences = [RepeatPreference(id: "", hidden: true, snapshot: item)]
        XCTAssertThrowsError(try ledger.validate())
        ledger.repeatPreferences = [RepeatPreference(id: item.id, hidden: true, snapshot: item)]
        XCTAssertNoThrow(try ledger.validate())
    }
    func testOnlyHiddenSnapshotsMayReferenceMissingAccounts() throws {
        var ledger = frequentLedger()
        let item = try XCTUnwrap(EntryHistory.suggestedRepeats(in: ledger, now: now).first)
        try EntryHistory.setHidden(item, hidden: true, in: &ledger)
        ledger.entries = []; ledger.accounts = []
        XCTAssertNoThrow(try ledger.validate())
        let decoded = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(decoded, ledger); XCTAssertNoThrow(try decoded.validate())
        XCTAssertEqual(EntryHistory.hiddenRepeats(in: decoded, now: Dates.addDays(31, to: now)).first?.entry, item)
        ledger.repeatPreferences = [RepeatPreference(id: item.id, snapshot: item)]
        XCTAssertThrowsError(try ledger.validate())
        ledger.repeatPreferences = [RepeatPreference(id: item.id, pinned: item)]
        XCTAssertThrowsError(try ledger.validate())
        ledger.repeatPreferences = [RepeatPreference(id: item.id, pinned: item, hidden: true, snapshot: item)]
        XCTAssertThrowsError(try ledger.validate())
    }
    func testUnhideReplacesDeletedOrArchivedAccountWithActiveDefault() throws {
        for deleted in [false, true] {
            var ledger = frequentLedger()
            let item = try XCTUnwrap(EntryHistory.suggestedRepeats(in: ledger, now: now).first)
            try EntryHistory.setHidden(item, hidden: true, in: &ledger)
            ledger.entries = []
            if deleted { ledger.accounts = [] } else { ledger.accounts[0].archived = true }
            let account = Account(name: "现金", kind: .cash, at: now); ledger.accounts.append(account)
            XCTAssertNoThrow(try ledger.validate())
            let later = Dates.addDays(31, to: now)
            XCTAssertEqual(EntryHistory.hiddenRepeats(in: ledger, now: later).first?.entry, item)
            try EntryHistory.unhide(item.id, in: &ledger, now: later)
            var restored = item; restored.accountID = account.id
            XCTAssertEqual(EntryHistory.repeats(in: ledger, now: later), [restored])
            XCTAssertEqual(ledger.repeatPreferences?.first?.pinned, restored); XCTAssertNoThrow(try ledger.validate())
        }
    }
    func testUnhideWithoutActiveAccountsKeepsHiddenSnapshotAtomically() throws {
        for deleted in [false, true] {
            var ledger = frequentLedger()
            let item = try XCTUnwrap(EntryHistory.suggestedRepeats(in: ledger, now: now).first)
            try EntryHistory.setHidden(item, hidden: true, in: &ledger)
            ledger.entries = []
            if deleted { ledger.accounts = [] } else { ledger.accounts[0].archived = true }
            let before = ledger
            XCTAssertThrowsError(try EntryHistory.unhide(item.id, in: &ledger, now: Dates.addDays(31, to: now))) {
                XCTAssertEqual($0 as? YubaiError, .invalid("请先添加账户。"))
            }
            XCTAssertEqual(ledger, before); XCTAssertNoThrow(try ledger.validate())
        }
    }
    private func frequentLedger(purpose: String = "午饭", amount: Int64 = 1000) -> Ledger {
        var ledger = FutureLedgerFixture.ledger()
        for day in ["2026-11-18", "2026-11-19"] {
            var entry = FutureLedgerFixture.entry(ledger, date: day, amount: amount, title: purpose)
            entry.recordedAt = entry.date; entry.subcategory = ledger.categories.first { $0.name == "餐饮" }?.subcategories.first
            ledger.entries.append(entry)
        }
        return ledger
    }
    func testMultiTypeRepeatsExpenseIncomeAndTransferWithOneTapRecording() throws {
        var ledger = FutureLedgerFixture.ledger()
        let bank = ledger.accounts[0]
        let cash = Account(name: "微信零钱", kind: .cash, balance: 50_000, at: d("2026-01-01"))
        let credit = Account(name: "招行信用卡", kind: .credit, balance: -20_000, at: d("2026-01-01"))
        let invest = Account(name: "基金账户", kind: .investment, balance: 100_000, at: d("2026-01-01"))
        ledger.accounts.append(contentsOf: [cash, credit, invest])

        // Legacy repeat JSON without `nature` decodes as `.expense`.
        let legacyJSON = #"{"id":"legacy-1","purpose":"午饭","amount":2500,"category":"餐饮","accountID":"\#(bank.id.uuidString)"}"#
        let decodedLegacy = try JSONDecoder().decode(EntryHistory.Repeat.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.nature, .expense)
        XCTAssertNil(decodedLegacy.otherAccountID)
        XCTAssertNil(decodedLegacy.savingsSide)

        // Add income repeat; reject expense category on income repeat.
        XCTAssertThrowsError(try EntryHistory.addRepeat(purpose: "稿费", amount: 50_000, nature: .income, category: "餐饮", subcategory: nil, accountID: bank.id, in: &ledger, now: now))
        try EntryHistory.addRepeat(purpose: "稿费", amount: 50_000, nature: .income, category: "兼职劳务", subcategory: nil, accountID: bank.id, in: &ledger, now: now)

        // Add transfer repeats (plain transfer, credit repayment, and bank -> investment with savingsSide).
        XCTAssertThrowsError(try EntryHistory.addRepeat(purpose: "自转", amount: 10_000, nature: .transfer, category: "转账", subcategory: nil, accountID: bank.id, otherAccountID: bank.id, in: &ledger, now: now))
        XCTAssertThrowsError(try EntryHistory.addRepeat(purpose: "零元转", amount: 0, nature: .transfer, category: "转账", subcategory: nil, accountID: bank.id, otherAccountID: cash.id, in: &ledger, now: now))
        try EntryHistory.addRepeat(purpose: "转微信", amount: 10_000, nature: .transfer, category: "转账", subcategory: nil, accountID: bank.id, otherAccountID: cash.id, in: &ledger, now: now)
        try EntryHistory.addRepeat(purpose: "还招行", amount: 20_000, nature: .transfer, category: "转账", subcategory: nil, accountID: bank.id, otherAccountID: credit.id, in: &ledger, now: now)
        try EntryHistory.addRepeat(purpose: "定投基金", amount: 30_000, nature: .transfer, category: "转账", subcategory: nil, accountID: bank.id, otherAccountID: invest.id, savingsSide: .savings, in: &ledger, now: now)

        try ledger.validate()
        let roundTrip = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(roundTrip, ledger)

        let repeats = EntryHistory.repeats(in: ledger, now: now, limit: 10)
        XCTAssertEqual(repeats.count, 4)

        // 1-tap recording for income, plain transfer, credit repayment, and investment buy from savings.
        let incomeItem = try XCTUnwrap(repeats.first { $0.purpose == "稿费" })
        let incomeChange = try EntryHistory.repeatChange(incomeItem, in: ledger, now: now)
        guard case .addEntry(let incomeEntry) = incomeChange.items.first else { return XCTFail("expected income addEntry") }
        XCTAssertEqual(incomeEntry.nature, .income)
        XCTAssertEqual(incomeEntry.category, "兼职劳务")
        XCTAssertEqual(incomeEntry.amount, 50_000)

        let repayItem = try XCTUnwrap(repeats.first { $0.purpose == "还招行" })
        let repayChange = try EntryHistory.repeatChange(repayItem, in: ledger, now: now)
        guard case .addEntry(let repayEntry) = repayChange.items.first else { return XCTFail("expected repayment addEntry") }
        XCTAssertEqual(repayEntry.nature, .repayment)
        XCTAssertEqual(repayEntry.accountID, bank.id)
        XCTAssertEqual(repayEntry.otherAccountID, credit.id)

        let investItem = try XCTUnwrap(repeats.first { $0.purpose == "定投基金" })
        let investChange = try EntryHistory.repeatChange(investItem, in: ledger, now: now)
        guard case .addEntry(let investEntry) = investChange.items.first else { return XCTFail("expected investBuy addEntry") }
        XCTAssertEqual(investEntry.nature, .investBuy)
        XCTAssertEqual(investEntry.savingsSide, .savings)

        // Edit transfer repeat in-place to income repeat and verify persistence.
        let transferItem = try XCTUnwrap(repeats.first { $0.purpose == "转微信" })
        try EntryHistory.updateRepeat(id: transferItem.id, purpose: "返现", amount: 800, nature: .income,
                                      category: "其他收入", subcategory: nil, accountID: cash.id, in: &ledger)
        let edited = try XCTUnwrap(EntryHistory.repeats(in: ledger, now: now, limit: 10).first { $0.id == transferItem.id })
        XCTAssertEqual(edited.nature, .income)
        XCTAssertNil(edited.otherAccountID)
        XCTAssertEqual(edited.category, "其他收入")

        // Repeated 30-day income & transfer entries surface in suggestedRepeats.
        for day in ["2026-11-18", "2026-11-19"] {
            var inc = Entry(date: d(day), amount: 88_000, nature: .income, accountID: bank.id, title: "咨询费", category: "兼职劳务")
            inc.recordedAt = inc.date
            var xfer = Entry(date: d(day), amount: 5_000, nature: .transfer, accountID: bank.id, title: "零花钱")
            xfer.otherAccountID = cash.id; xfer.recordedAt = xfer.date
            ledger.entries.append(contentsOf: [inc, xfer])
        }
        let suggested = EntryHistory.suggestedRepeats(in: ledger, now: now, limit: 10)
        XCTAssertTrue(suggested.contains { $0.purpose == "咨询费" && $0.nature == .income })
        XCTAssertTrue(suggested.contains { $0.purpose == "零花钱" && $0.nature == .transfer && $0.otherAccountID == cash.id })
    }

    func testAssistantDescriptionUsesInterfaceWordsAndMoneyValuesAreUnchanged() throws {
        let description = ReadOnlyTool.getFunds.description
        for word in ["这个月要攒", "存着", "现金余额", "信用卡欠款", "还要付"] { XCTAssertTrue(description.contains(word), word) }
        for word in ["日均", "\u{5b58}\u{7740}\u{4e0d}\u{52a8}", "固定收付"] { XCTAssertFalse(description.contains(word)) }
        let ledger = FutureLedgerFixture.ledger(), funds = Finance.funds(ledger, now: now)
        let result = try ReadOnlyTool.getFunds.run(.object([:]), ToolContext(ledger: ledger, now: now))
        XCTAssertEqual(result["available"], .money(funds.available)); XCTAssertEqual(result["saving_target"], .money(funds.savingTarget))
    }
}
