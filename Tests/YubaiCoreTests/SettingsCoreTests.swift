import XCTest
@testable import YubaiCore

final class SettingsCoreTests: XCTestCase {
    private func d(_ text: String) -> Date { Dates.parse(text)! }

    // MARK: Weekend payday shift

    func testWeekendShiftMovesSaturdayAndSundayToFriday() {
        XCTAssertEqual(CycleStart.shifted(d("2026-11-28")), d("2026-11-27"))
        XCTAssertEqual(CycleStart.shifted(d("2026-11-29")), d("2026-11-27"))
        XCTAssertEqual(CycleStart.shifted(d("2026-11-30")), d("2026-11-30"))
    }

    func testCycleOffKeepsNominalDayAndOnStartsOnFridayBeforeASaturdayPayday() {
        let off = CycleStart.cycle(day: 10, weekendShift: false, now: d("2026-10-09 12:00"))
        XCTAssertEqual(off.start, d("2026-09-10")); XCTAssertEqual(off.end, d("2026-10-09"))
        let on = CycleStart.cycle(day: 10, weekendShift: true, now: d("2026-10-09 12:00"))
        XCTAssertEqual(on.start, d("2026-10-09")); XCTAssertEqual(on.end, d("2026-11-09"))
        let plain = CycleStart.cycle(day: 10, weekendShift: true, now: d("2026-11-23 12:00"))
        XCTAssertEqual(plain.start, d("2026-11-10")); XCTAssertEqual(plain.end, d("2026-12-09"))
        let next = CycleStart.nextCycle(day: 10, weekendShift: false, now: d("2026-11-23 12:00"))
        XCTAssertEqual(next.start, d("2026-12-10")); XCTAssertEqual(next.end, d("2027-01-09"))
    }

    func testLastDayOptionClampsToMonthEndAndShiftsSundayAndSaturday() {
        let off = CycleStart.cycle(day: CycleStart.lastDay, weekendShift: false, now: d("2026-02-15"))
        XCTAssertEqual(off.start, d("2026-01-31")); XCTAssertEqual(off.end, d("2026-02-27"))
        let on = CycleStart.cycle(day: CycleStart.lastDay, weekendShift: true, now: d("2026-02-15"))
        XCTAssertEqual(on.start, d("2026-01-30")); XCTAssertEqual(on.end, d("2026-02-26"))
        let sunday = CycleStart.cycle(day: CycleStart.lastDay, weekendShift: true, now: d("2026-05-30"))
        XCTAssertEqual(sunday.start, d("2026-05-29")); XCTAssertEqual(sunday.end, d("2026-06-29"))
    }

    func testLedgerCycleUsesStoredDayAndShiftWithoutASalaryPlan() throws {
        var ledger = Ledger()
        try CycleStart.set(day: 10, weekendShift: true, in: &ledger, now: d("2026-10-01"))
        XCTAssertEqual(ledger.cycleAnchor, .payday)
        XCTAssertEqual(CycleStart.day(in: ledger, now: d("2026-10-01")), 10)
        let cycle = Finance.cycle(in: ledger, now: d("2026-10-09 12:00"))
        XCTAssertEqual(cycle.start, d("2026-10-09")); XCTAssertEqual(cycle.end, d("2026-11-09"))
        XCTAssertTrue(Finance.cycleInfo(in: ledger, now: d("2026-10-09 12:00")).known)
        ledger.preferences.paydayWeekendShift = nil
        XCTAssertEqual(Finance.cycle(in: ledger, now: d("2026-10-09 12:00")).start, d("2026-09-10"))
        XCTAssertThrowsError(try CycleStart.set(day: 0, weekendShift: false, in: &ledger, now: d("2026-10-01")))
    }

    func testSalaryPlanScheduleShiftsWeekendPaydayOnlyWhenOn() {
        var ledger = Ledger()
        let bank = Account(name: "Bank", balance: 100_000, at: d("2026-08-01"))
        ledger.accounts = [bank]; ledger.cycleAnchor = .payday
        var salary = Plan(title: "工资", amount: 800_000, dueDate: d("2026-08-10"), frequency: .monthly, inflow: true, category: "工资奖金", nature: .income)
        salary.accountID = bank.id
        ledger.plans = [salary]
        XCTAssertEqual(Finance.cycle(in: ledger, now: d("2026-10-09 12:00")).start, d("2026-09-10"))
        ledger.preferences.paydayWeekendShift = true
        let shifted = Finance.cycle(in: ledger, now: d("2026-10-09 12:00"))
        XCTAssertEqual(shifted.start, d("2026-10-09")); XCTAssertEqual(shifted.end, d("2026-11-09"))
    }

    func testChangingDayKeepsSalaryAmountAndAccount() throws {
        var ledger = Ledger()
        let bank = Account(name: "Bank", balance: 100_000, at: d("2026-08-01"))
        ledger.accounts = [bank]
        try Payday.configure(day: 10, amount: 1_850_000, accountID: bank.id, in: &ledger, now: d("2026-11-23 12:00"))
        try CycleStart.set(day: 15, weekendShift: false, in: &ledger, now: d("2026-11-23 12:00"))
        let plan = try XCTUnwrap(Finance.anchorPlan(in: ledger, now: d("2026-11-23 12:00")))
        XCTAssertEqual(plan.monthlyDay, 15); XCTAssertEqual(plan.amount, 1_850_000); XCTAssertEqual(plan.accountID, bank.id)
        XCTAssertEqual(CycleStart.day(in: ledger, now: d("2026-11-23 12:00")), 15)
    }

    // MARK: Monthly fixed total and chips

    func testMonthlyFixedTotalConvertsYearly() throws {
        var ledger = Ledger()
        let now = d("2026-11-23 12:00")
        let gym = Plan(title: "超级猩猩", amount: 30_000, dueDate: d("2026-12-15"), frequency: .monthly)
        let yearly = Plan(title: "域名", amount: 12_000, dueDate: d("2027-03-01"), frequency: .yearly)
        let usd = Plan(title: "Claude", amount: 14_400, dueDate: d("2026-12-01"), frequency: .monthly)
        var stopped = Plan(title: "停了", amount: 99_900, dueDate: d("2026-12-01"), frequency: .monthly); stopped.active = false
        let salary = Plan(title: "工资", amount: 1_850_000, dueDate: d("2026-12-10"), frequency: .monthly, inflow: true, category: "工资奖金", nature: .income)
        let once = Plan(title: "一次", amount: 5_000, dueDate: d("2026-12-01"))
        ledger.plans = [gym, yearly, usd, stopped, salary, once]
        let total = SettingsSummary.monthlyFixed(in: ledger, now: now)
        XCTAssertEqual(total.count, 3)
        XCTAssertEqual(total.total, 30_000 + 1_000 + 14_400)
        XCTAssertEqual(SettingsSummary.subscriptions(in: ledger, now: now).map(\.plan.title), ["Claude", "超级猩猩", "域名"])
        // 固定收支 lists 工资 too, and a one-off plan until its day (YHU-37); the monthly total stays repeating payments only.
        XCTAssertEqual(SettingsSummary.fixedPlans(in: ledger, now: now).map(\.plan.title), ["Claude", "一次", "工资", "超级猩猩", "域名"])
        let december = DateInterval(start: d("2026-12-01"), end: d("2027-01-01"))
        XCTAssertEqual(SettingsSummary.occurrences(of: gym, in: december), [d("2026-12-15")])
        XCTAssertEqual(SettingsSummary.occurrences(of: yearly, in: december), [])
    }

    func testSavingChipsUseTenAndTwentyPercentOfTakeHomePay() {
        XCTAssertEqual(SettingsSummary.savingChips(takeHome: 1_850_000), [185_000, 370_000])
    }

    // MARK: Export

    func testCSVExportFiltersByCycleRange() throws {
        var ledger = Ledger()
        let bank = Account(name: "Bank", balance: 0, at: d("2026-01-01")); ledger.accounts = [bank]
        try CycleStart.set(day: 10, weekendShift: false, in: &ledger, now: d("2026-11-23"))
        for day in ["2026-10-12", "2026-11-09", "2026-11-10", "2026-11-22"] {
            ledger.entries.append(Entry(date: d(day + " 12:00"), amount: 1_000, accountID: bank.id, title: day, category: "餐饮"))
        }
        var deleted = Entry(date: d("2026-11-20"), amount: 1, accountID: bank.id, title: "gone", category: "餐饮"); deleted.deletedAt = d("2026-11-21")
        ledger.entries.append(deleted)
        let now = d("2026-11-23 12:00")
        let current = ExportRange.current.interval(in: ledger, now: now)
        let previous = ExportRange.previous.interval(in: ledger, now: now)
        XCTAssertEqual(current, d("2026-11-10")...d("2026-12-09"))
        XCTAssertEqual(previous, d("2026-10-10")...d("2026-11-09"))
        XCTAssertEqual(LedgerBackup.exportCount(ledger, in: current), 2)
        XCTAssertEqual(LedgerBackup.exportCount(ledger, in: previous), 2)
        XCTAssertEqual(LedgerBackup.exportCount(ledger, in: nil), 4)
        let csv = String(decoding: LedgerBackup.entriesCSV(ledger, in: current), as: UTF8.self)
        XCTAssertTrue(csv.contains("2026-11-22")); XCTAssertFalse(csv.contains("2026-11-09")); XCTAssertFalse(csv.contains("gone"))
        XCTAssertEqual(csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }.count, 3)
    }

    // MARK: Tolerant decoding

    func testNewOptionalFieldsDecodeFromOldAndMalformedLedgers() throws {
        var ledger = Ledger()
        let bank = Account(name: "Bank", kind: .credit, balance: -10, at: d("2026-01-01")); ledger.accounts = [bank]
        ledger.plans = [Plan(title: "Netflix", amount: 100, dueDate: d("2026-12-01"), frequency: .monthly)]
        let data = try JSONEncoder().encode(ledger)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var preferences = try XCTUnwrap(json["preferences"] as? [String: Any])
        for key in ["paydayWeekendShift", "cycleStartDay", "assistantTone", "weeklyReviewTime"] { XCTAssertNil(preferences[key]) }
        let old = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.preferences.paydayWeekendShift); XCTAssertFalse(old.preferences.shiftsWeekendPayday)
        XCTAssertEqual(old.preferences.tone, .gentle); XCTAssertEqual(old.preferences.reviewTime, .standard)
        XCTAssertNil(old.plans[0].iconSlug); XCTAssertNil(old.accounts[0].creditStatementDay)

        preferences["paydayWeekendShift"] = "yes"; preferences["assistantTone"] = "shouty"
        preferences["weeklyReviewTime"] = ["weekday": 9, "hour": 21, "minute": 0]; preferences["cycleStartDay"] = 40
        json["preferences"] = preferences
        let malformed = try JSONDecoder().decode(Ledger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(malformed.preferences.paydayWeekendShift); XCTAssertNil(malformed.preferences.assistantTone)
        XCTAssertNil(malformed.preferences.weeklyReviewTime); XCTAssertNil(malformed.preferences.cycleStartDay)

        var updated = ledger
        updated.preferences.paydayWeekendShift = true; updated.preferences.assistantTone = .direct
        updated.preferences.weeklyReviewTime = WeeklyReviewTime(weekday: 5, hour: 8, minute: 30)
        updated.plans[0].iconSlug = "netflix"; updated.accounts[0].creditStatementDay = 5
        let round = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(updated))
        XCTAssertEqual(round.preferences.paydayWeekendShift, true); XCTAssertEqual(round.preferences.tone, .direct)
        XCTAssertEqual(round.preferences.reviewTime, WeeklyReviewTime(weekday: 5, hour: 8, minute: 30))
        XCTAssertEqual(round.plans[0].iconSlug, "netflix"); XCTAssertEqual(round.accounts[0].creditStatementDay, 5)

        updated.accounts[0].creditStatementDay = 32
        XCTAssertThrowsError(try updated.validate())
    }

    func testBrandCatalogHasAColourForEveryEntry() {
        XCTAssertFalse(BrandIcons.catalog.isEmpty)
        for icon in BrandIcons.catalog {
            let hex = icon.hex ?? ""
            XCTAssertNotNil(hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression), icon.slug)
        }
    }

    // MARK: Accounts and onboarding

    func testAccountsAddUpdateAndArchive() throws {
        var ledger = Ledger()
        let now = d("2026-11-23 12:00")
        let id = try Accounts.add(.init(name: "招行信用卡", kind: .credit, balance: -321_680), in: &ledger, now: now)
        XCTAssertThrowsError(try Accounts.add(.init(name: "招行信用卡", kind: .bank, balance: 0), in: &ledger, now: now))
        XCTAssertThrowsError(try Accounts.add(.init(name: "  ", kind: .bank, balance: 0), in: &ledger, now: now))
        try Accounts.update(id, .init(creditLimit: 3_000_000, statementDay: .some(5), paymentDay: .some(23)), in: &ledger, now: now)
        XCTAssertEqual(ledger.accounts[0].creditStatementDay, 5); XCTAssertEqual(ledger.accounts[0].creditPaymentDay, 23)
        XCTAssertEqual(ledger.accounts[0].anchorBalance, -321_680)
        try Accounts.update(id, .init(name: "信用卡"), in: &ledger, now: now)
        XCTAssertEqual(ledger.accounts[0].name, "信用卡"); XCTAssertEqual(ledger.accounts[0].creditLimit, 3_000_000)
        // YHU-34: money still owed would vanish from every list, so the balance is cleared first.
        XCTAssertThrowsError(try Accounts.archive(id, in: &ledger, now: now))
        try Accounts.archive(id, clearBalance: true, in: &ledger, now: now)
        XCTAssertTrue(ledger.accounts[0].archived)
    }

    func testInvestmentAccountArchiveRemovesFromAssetsAndPreservesLedgerValidity() throws {
        var ledger = Ledger()
        let now = d("2026-11-23 12:00")
        let bankID = try Accounts.add(.init(name: "招行储蓄", kind: .bank, balance: 2_000_000), in: &ledger, now: now)
        let fundID = try Accounts.add(.init(name: "基金", kind: .investment, balance: 4_000_000), in: &ledger, now: now)
        var buy = Entry(date: now, amount: 100_000, nature: .investBuy, accountID: bankID, title: "定投基金", savingsSide: .spendable)
        buy.otherAccountID = fundID
        ledger.entries.append(buy)
        try ledger.validate()

        let spendableBefore = Finance.funds(ledger, now: now).available
        XCTAssertEqual(OverviewAnalytics.assets(in: ledger, now: now).investments.map(\.id), [fundID])
        XCTAssertTrue(EntrySaveMapper.selectableAccounts(in: ledger).contains { $0.id == fundID })

        try Accounts.archive(fundID, clearBalance: true, in: &ledger, now: now)

        XCTAssertTrue(ledger.accounts.first { $0.id == fundID }?.archived == true)
        XCTAssertTrue(OverviewAnalytics.assets(in: ledger, now: now).investments.isEmpty)
        XCTAssertFalse(EntrySaveMapper.selectableAccounts(in: ledger).contains { $0.id == fundID })
        XCTAssertEqual(Finance.funds(ledger, now: now).available, spendableBefore)
        XCTAssertNoThrow(try ledger.validate())
    }

    func testArchivedAccountNameCanBeReusedByAddAndRename() throws {
        let now = d("2026-11-23 12:00")
        for kind in [AccountKind.investment, .bank, .credit, .cash] {
            var ledger = Ledger()
            let old = try Accounts.add(.init(name: "投资", kind: kind, balance: 0), in: &ledger, now: now)
            let other = try Accounts.add(.init(name: "零钱", kind: .cash, balance: 0), in: &ledger, now: now)
            try Accounts.archive(old, in: &ledger, now: now)
            XCTAssertNil(AccountFormCheck.nameProblem("投资", in: ledger), "\(kind)")
            let new = try Accounts.add(.init(name: " 投资 ", kind: kind, balance: 0), in: &ledger, now: now)
            XCTAssertNotEqual(new, old)
            XCTAssertEqual(ledger.accounts.filter { $0.name == "投资" }.count, 2)
            XCTAssertNoThrow(try ledger.validate())
            // Both 投资 in use now: neither a third account nor a rename may take it.
            XCTAssertThrowsError(try Accounts.add(.init(name: "投资", kind: .bank, balance: 0), in: &ledger, now: now))
            XCTAssertThrowsError(try Accounts.update(other, .init(name: "投资"), in: &ledger, now: now))
            XCTAssertEqual(AccountFormCheck.nameProblem("投资", excluding: other, in: ledger)?.message, "已有同名账户")
        }
    }

    func testRenameToAnArchivedAccountsName() throws {
        var ledger = Ledger()
        let now = d("2026-11-23 12:00")
        let old = try Accounts.add(.init(name: "招行储蓄", kind: .bank, balance: 0), in: &ledger, now: now)
        let current = try Accounts.add(.init(name: "工行储蓄", kind: .bank, balance: 0), in: &ledger, now: now)
        try Accounts.archive(old, in: &ledger, now: now)
        XCTAssertNil(AccountFormCheck.nameProblem("招行储蓄", excluding: current, in: ledger))
        try Accounts.update(current, .init(name: "招行储蓄"), in: &ledger, now: now)
        XCTAssertEqual(ledger.accounts.first { $0.id == current }?.name, "招行储蓄")
        XCTAssertNoThrow(try ledger.validate())
    }

    func testSameNamedArchivedAndActiveAccountsKeepTheirOwnEntries() throws {
        var ledger = Ledger()
        let start = d("2026-11-01 12:00"), later = d("2026-11-20 12:00")
        let old = try Accounts.add(.init(name: "投资", kind: .bank, balance: 1_000_00), in: &ledger, now: start)
        ledger.entries.append(Entry(date: d("2026-11-05 12:00"), amount: 200_00, accountID: old, title: "旧账"))
        // An account archived by an older build may still hold money (YHU-34 now clears it first).
        ledger.accounts[0].archived = true
        let new = try Accounts.add(.init(name: "投资", kind: .bank, balance: 500_00), in: &ledger, now: later)
        ledger.entries.append(Entry(date: d("2026-11-21 12:00"), amount: 30_00, accountID: new, title: "新账"))
        XCTAssertNoThrow(try ledger.validate())

        let now = d("2026-11-23 12:00")
        let oldAccount = try XCTUnwrap(ledger.accounts.first { $0.id == old })
        let newAccount = try XCTUnwrap(ledger.accounts.first { $0.id == new })
        XCTAssertEqual(Finance.balance(oldAccount, in: ledger, at: now), 800_00)
        XCTAssertEqual(Finance.balance(newAccount, in: ledger, at: now), 470_00)
        XCTAssertEqual(OverviewAnalytics.assets(in: ledger, now: now).accounts.map(\.account.id), [new])
        XCTAssertEqual(EntrySaveMapper.selectableAccounts(in: ledger).map(\.id), [new])
    }

    func testOnboardingWritesCycleSavingAndAccountsInOneSave() throws {
        var ledger = Ledger()
        let now = d("2026-11-23 12:00")
        try Onboarding.finish(day: 10, takeHome: 1_850_000, saving: 500_000, accounts: [
            .init(name: "招行储蓄", kind: .bank, balance: 3_218_000),
            .init(name: "支付宝", kind: .cash, balance: 2_499_960),
            .init(name: "信用卡", kind: .credit, balance: -321_680),
        ], in: &ledger, now: now)
        XCTAssertTrue(ledger.preferences.onboardingComplete)
        XCTAssertEqual(ledger.accounts.map(\.name), ["招行储蓄", "支付宝", "信用卡"])
        XCTAssertEqual(ledger.savingRule, .fixed(500_000))
        XCTAssertEqual(CycleStart.day(in: ledger, now: now), 10)
        XCTAssertEqual(Finance.anchorPlan(in: ledger, now: now)?.amount, 1_850_000)
        XCTAssertEqual(Finance.cycle(in: ledger, now: now).start, d("2026-11-10"))

        var failing = Ledger()
        XCTAssertThrowsError(try Onboarding.finish(day: 10, takeHome: 0, saving: 0, accounts: [
            .init(name: "A", kind: .bank, balance: 0), .init(name: "A", kind: .cash, balance: 0),
        ], in: &failing, now: now))
        XCTAssertTrue(failing.accounts.isEmpty)
    }

    func testPendingAndDayOccurrencesCoverBothNonAutoPayFixedIncomeAndExpense() throws {
        var ledger = Ledger()
        let now = d("2026-12-09 12:00")
        let bank = Account(name: "招行储蓄", balance: 1_000_000, at: d("2026-01-01"))
        ledger.accounts = [bank]

        var rent = Plan(title: "房租", amount: 300_000, dueDate: d("2026-12-05"), frequency: .monthly, category: "居住")
        rent.accountID = bank.id; rent.autoPay = false
        var sideIncome = Plan(title: "房租收入", amount: 150_000, dueDate: d("2026-12-05"), frequency: .monthly, inflow: true, category: "其他收入", nature: .income)
        sideIncome.accountID = bank.id; sideIncome.autoPay = false
        var futureSub = Plan(title: "视频会员", amount: 2_500, dueDate: d("2026-12-20"), frequency: .monthly, category: "娱乐")
        futureSub.accountID = bank.id; futureSub.autoPay = false
        ledger.plans = [rent, sideIncome, futureSub]

        let pending = SettingsSummary.pendingFixedOccurrences(in: ledger, now: now)
        XCTAssertEqual(Set(pending.map(\.title)), ["房租", "房租收入"])
        XCTAssertTrue(pending.allSatisfy { $0.state == .due })

        let dec5 = SettingsSummary.dayOccurrences(on: d("2026-12-05"), in: ledger, now: now)
        XCTAssertEqual(dec5.count, 2)
        XCTAssertTrue(dec5.contains { $0.title == "房租" && !$0.inflow && $0.state == .due })
        XCTAssertTrue(dec5.contains { $0.title == "房租收入" && $0.inflow && $0.state == .due })

        let dec20 = SettingsSummary.dayOccurrences(on: d("2026-12-20"), in: ledger, now: now)
        XCTAssertEqual(dec20.map(\.title), ["视频会员"])
        XCTAssertEqual(dec20.first?.state, .upcoming)

        let monthAll = SettingsSummary.monthOccurrences(in: now, ledger: ledger, now: now)
        XCTAssertEqual(monthAll.count, 3)

        // Settling non-autoPay fixed income records an income entry and removes it from pending.
        try FixedFlows.settle(planID: sideIncome.id, occurrence: d("2026-12-05"), in: ledger, now: now).apply(to: &ledger)
        XCTAssertEqual(ledger.entries.last?.nature, .income)
        XCTAssertEqual(SettingsSummary.pendingFixedOccurrences(in: ledger, now: now).map(\.title), ["房租"])
    }
}
