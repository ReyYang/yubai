import XCTest
@testable import YubaiCore

/// 首页 bill list: which bills show, in what order, grouped by day with each day's net;
/// which bills still wait for money back; search inside a drill-down; the day line; the hero's pace.
final class HomeBillListTests: XCTestCase {
    private let account = UUID()
    /// Monday 30 November 2026, evening.
    private let now = Dates.parse("2026-11-30 20:00:00")!

    private func at(_ text: String) -> Date { Dates.parse(text)! }
    private func bill(_ title: String, _ amount: Int64, _ date: String, nature: Nature = .expense, category: String = "餐饮",
                      id: String? = nil, recorded: String? = nil) -> Entry {
        var entry = Entry(date: at(date), amount: amount, nature: nature, accountID: account, title: title, category: category)
        if let id { entry.id = UUID(uuidString: id)! }
        entry.recordedAt = recorded.map(at)
        return entry
    }
    private func ledger(_ entries: [Entry]) -> Ledger {
        var ledger = Ledger()
        ledger.entries = entries
        return ledger
    }
    private func titles(_ list: HomeBillList) -> [[String]] { list.days.map { $0.entries.map(\.title) } }

    // MARK: Order and days

    func testSameDayLaterRecordedFirstThenBillTimeThenId() {
        let list = HomeBillList(ledger: ledger([
            bill("早饭", 800, "2026-11-30 08:00:00"),
            bill("晚饭", 4_500, "2026-11-30 19:00:00"),
            bill("午饭A", 3_200, "2026-11-30 12:00:00", recorded: "2026-11-30 12:05:00"),
            bill("午饭B", 2_000, "2026-11-30 12:00:00", recorded: "2026-11-30 12:30:00"),
            bill("咖啡1", 1_800, "2026-11-30 15:00:00", id: "00000000-0000-0000-0000-00000000000A"),
            bill("咖啡2", 1_800, "2026-11-30 15:00:00", id: "00000000-0000-0000-0000-00000000000B"),
        ]), now: now, filter: nil)
        XCTAssertEqual(titles(list), [["晚饭", "咖啡2", "咖啡1", "午饭B", "午饭A", "早饭"]])
    }

    func testDayPickedFromTheCalendarSortsByWhenItWasRecorded() {
        // 记一笔 sets 0:00 when a day is picked; the bill recorded last still comes first inside its day.
        let list = HomeBillList(ledger: ledger([
            bill("默认今天", 3_000, "2026-11-30 09:10:00", recorded: "2026-11-30 09:10:00"),
            bill("后来选了今天", 1_200, "2026-11-30 00:00:00", recorded: "2026-11-30 18:40:00"),
            bill("导入", 5_000, "2026-11-30 12:00:00"),
            bill("今天补记昨天", 800, "2026-11-29 00:00:00", recorded: "2026-11-30 19:00:00"),
            bill("昨天导入", 900, "2026-11-29 21:00:00"),
        ]), now: now, filter: nil)
        XCTAssertEqual(titles(list), [["后来选了今天", "导入", "默认今天"], ["今天补记昨天", "昨天导入"]])
    }

    func testDaysNewestFirstWithRunningOffsets() {
        let list = HomeBillList(ledger: ledger([
            bill("周六", 1_000, "2026-11-28 10:00:00"),
            bill("今天1", 2_000, "2026-11-30 09:00:00"),
            bill("昨天", 3_000, "2026-11-29 23:59:00"),
            bill("今天2", 4_000, "2026-11-30 00:01:00"),
        ]), now: now, filter: nil)
        XCTAssertEqual(list.days.map(\.day), [at("2026-11-30 00:00:00"), at("2026-11-29 00:00:00"), at("2026-11-28 00:00:00")])
        XCTAssertEqual(titles(list), [["今天1", "今天2"], ["昨天"], ["周六"]])
        XCTAssertEqual(list.days.map(\.offset), [0, 2, 3])
        XCTAssertEqual(list.days.map(\.net), [-6_000, -3_000, -1_000])
        XCTAssertEqual(list.count, 4)
        XCTAssertEqual(list.net, -10_000)
    }

    func testDailyNetAddsIncomeAndRefundsAndIgnoresTransfers() {
        let list = HomeBillList(ledger: ledger([
            bill("超市", 10_000, "2026-11-30 10:00:00", category: "购物"),
            bill("超市退款", 3_000, "2026-11-30 11:00:00", nature: .refund, category: "购物"),
            bill("工资", 50_000, "2026-11-30 12:00:00", nature: .income, category: "工资"),
            bill("转到储蓄卡", 100_000, "2026-11-30 13:00:00", nature: .transfer, category: "转账"),
            bill("还信用卡", 20_000, "2026-11-30 14:00:00", nature: .repayment, category: "还款"),
        ]), now: now, filter: nil)
        XCTAssertEqual(list.days.map(\.net), [43_000])
        XCTAssertEqual(list.count, 5)
        XCTAssertEqual(HomeBillList.net([]), 0)
    }

    func testDeletedAndFutureBillsAreLeftOut() {
        var deleted = bill("删掉的", 1_000, "2026-11-30 09:00:00")
        deleted.deletedAt = at("2026-11-30 10:00:00")
        let list = HomeBillList(ledger: ledger([
            deleted,
            bill("明天的", 2_000, "2026-12-01 09:00:00"),
            bill("今晚晚些", 3_000, "2026-11-30 21:00:00"),
            bill("留下", 4_000, "2026-11-30 20:00:00"),
        ]), now: now, filter: nil)
        XCTAssertEqual(titles(list), [["留下"]])
        XCTAssertEqual(list.net, -4_000)
    }

    func testEmptyLedger() {
        let list = HomeBillList(ledger: Ledger(), now: now, filter: nil)
        XCTAssertEqual(list.days, [])
        XCTAssertEqual(list.count, 0)
        XCTAssertEqual(list.net, 0)
        XCTAssertEqual(Ledger().billsAwaitingRecovery(now: now), [])
        XCTAssertEqual(Ledger().searchBills("饭", now: now, scope: HomeBillFilter(categories: ["餐饮"])), [])
    }

    func testNineDigitAmounts() {
        let list = HomeBillList(ledger: ledger([
            bill("买房首付", 98_765_432_100, "2026-11-30 10:00:00", category: "居住"),
            bill("年终奖", 12_345_678_900, "2026-11-30 11:00:00", nature: .income, category: "工资"),
        ]), now: now, filter: nil)
        XCTAssertEqual(list.days.map(\.net), [-86_419_753_200])
        XCTAssertEqual(list.net, -86_419_753_200)
    }

    // MARK: Presets

    private var mixed: Ledger {
        ledger([
            bill("火锅", 20_000, "2026-11-30 19:00:00", category: "餐饮", id: "00000000-0000-0000-0000-000000000001"),
            bill("打车", 3_500, "2026-11-30 18:00:00", category: "交通", id: "00000000-0000-0000-0000-000000000002"),
            bill("外套", 60_000, "2026-11-20 12:00:00", category: "购物", id: "00000000-0000-0000-0000-000000000003"),
            bill("面包", 1_200, "2026-11-10 08:00:00", category: "餐饮", id: "00000000-0000-0000-0000-000000000004"),
        ])
    }
    private func shown(_ filter: HomeBillFilter, include: @escaping (Entry) -> Bool = { _ in true }) -> [String] {
        HomeBillList(ledger: mixed, now: now, filter: filter, include: include).days.flatMap { $0.entries.map(\.title) }
    }

    func testEachPresetNarrowsTheList() {
        XCTAssertEqual(shown(HomeBillFilter()), ["火锅", "打车", "外套", "面包"])
        XCTAssertEqual(shown(HomeBillFilter(category: "餐饮")), ["火锅", "面包"])
        XCTAssertEqual(shown(HomeBillFilter(categories: ["交通", "购物"])), ["打车", "外套"])
        XCTAssertEqual(shown(HomeBillFilter(interval: DateInterval(start: at("2026-11-15 00:00:00"), end: at("2026-11-30 19:00:00")))),
                       ["打车", "外套"])
        XCTAssertEqual(shown(HomeBillFilter(entryIDs: [UUID(uuidString: "00000000-0000-0000-0000-000000000004")!,
                                                      UUID(uuidString: "00000000-0000-0000-0000-000000000001")!])), ["火锅", "面包"])
        XCTAssertEqual(shown(HomeBillFilter(category: "餐饮", categories: ["交通"])), [])
        XCTAssertEqual(shown(HomeBillFilter(), include: { $0.title != "打车" }), ["火锅", "外套", "面包"])
    }

    func testRefundCountsUnderTheCategoryOfTheBillItRefunds() {
        var original = bill("聚餐", 40_000, "2026-11-29 19:00:00", category: "餐饮")
        original.id = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!
        var refund = bill("聚餐退款", 10_000, "2026-11-30 10:00:00", nature: .refund, category: "购物")
        refund.relatedEntryID = original.id
        let list = HomeBillList(ledger: ledger([original, refund]), now: now, filter: HomeBillFilter(category: "餐饮"))
        XCTAssertEqual(titles(list), [["聚餐退款"], ["聚餐"]])
        XCTAssertEqual(list.net, -30_000)
    }

    // MARK: 等回款

    func testBillsAwaitingRecovery() {
        var none = bill("自己吃", 5_000, "2026-11-28 12:00:00")
        none.id = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        var waiting = bill("出差打车", 8_000, "2026-11-28 12:00:00", category: "交通")
        waiting.id = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!
        waiting.pendingRecovery = .reimbursement
        var partly = bill("出差酒店", 60_000, "2026-11-28 12:00:00", category: "居住")
        partly.id = UUID(uuidString: "00000000-0000-0000-0000-000000000012")!
        partly.pendingRecovery = .reimbursement
        var paid = bill("出差机票", 120_000, "2026-11-28 12:00:00", category: "交通")
        paid.id = UUID(uuidString: "00000000-0000-0000-0000-000000000013")!
        paid.pendingRecovery = .reimbursement
        var split = bill("AA 聚餐", 30_000, "2026-11-28 19:00:00")
        split.id = UUID(uuidString: "00000000-0000-0000-0000-000000000014")!
        split.pendingRecovery = .split
        split.personalExpense = 10_000
        func refund(_ of: Entry, _ amount: Int64, _ date: String) -> Entry {
            var entry = bill("回款", amount, date, nature: .refund)
            entry.relatedEntryID = of.id
            return entry
        }
        var deletedRefund = refund(waiting, 8_000, "2026-11-29 09:00:00")
        deletedRefund.deletedAt = at("2026-11-29 10:00:00")
        let book = ledger([
            none, waiting, partly, paid, split,
            refund(partly, 50_000, "2026-11-29 09:00:00"),
            refund(paid, 100_000, "2026-11-29 09:00:00"), refund(paid, 20_000, "2026-11-30 09:00:00"),
            refund(split, 20_000, "2026-11-29 09:00:00"),
            deletedRefund,
        ])
        XCTAssertEqual(book.billsAwaitingRecovery(now: now), [waiting.id, partly.id])
        // A refund dated after the moment shown has not arrived yet.
        XCTAssertEqual(book.billsAwaitingRecovery(now: at("2026-11-29 20:00:00")), [waiting.id, partly.id, paid.id])
    }

    // MARK: Search

    private var searchable: Ledger {
        var noted = bill("滴滴", 3_500, "2026-11-30 18:00:00", category: "交通")
        noted.note = "加班回家"
        return ledger([
            noted,
            bill("麦当劳", 3_500, "2026-11-29 12:00:00", category: "餐饮"),
            bill("优衣库", 19_900, "2026-11-20 12:00:00", category: "购物"),
        ])
    }

    func testSearchMatchesNoteCategoryAmountAndDay() {
        XCTAssertEqual(searchable.searchBills("加班", now: now, scope: nil).map(\.title), ["滴滴"])
        XCTAssertEqual(searchable.searchBills("餐饮", now: now, scope: nil).map(\.title), ["麦当劳"])
        XCTAssertEqual(searchable.searchBills("交通 回家", now: now, scope: nil).map(\.title), ["滴滴"])
        // A whole number finds that many yuan, not every amount that contains the digits.
        XCTAssertEqual(searchable.searchBills("35", now: now, scope: nil).map(\.title), ["滴滴", "麦当劳"])
        XCTAssertEqual(searchable.searchBills("35.00", now: now, scope: nil).map(\.title), ["滴滴", "麦当劳"])
        XCTAssertEqual(searchable.searchBills("199", now: now, scope: nil).map(\.title), ["优衣库"])
        XCTAssertEqual(searchable.searchBills("19", now: now, scope: nil).map(\.title), [])
        XCTAssertEqual(searchable.searchBills("35 餐饮", now: now, scope: nil).map(\.title), ["麦当劳"])
        XCTAssertEqual(searchable.searchBills("11月20日", now: now, scope: nil).map(\.title), ["优衣库"])
        XCTAssertEqual(searchable.searchBills("11.29", now: now, scope: nil).map(\.title), ["麦当劳"])
        XCTAssertEqual(searchable.searchBills("   ", now: now, scope: nil).map(\.title), [])
    }

    func testSearchTermAmountAndDayRules() {
        XCTAssertTrue(BillSearchTerm.matchesAmount("243.8", cents: 24_382))
        XCTAssertTrue(BillSearchTerm.matchesAmount("243.82", cents: 24_382))
        XCTAssertTrue(BillSearchTerm.matchesAmount("¥1,234", cents: 123_456))
        XCTAssertTrue(BillSearchTerm.matchesAmount("−16.10", cents: 1_610))
        XCTAssertTrue(BillSearchTerm.matchesAmount("0.5", cents: 50))
        XCTAssertFalse(BillSearchTerm.matchesAmount("243.83", cents: 24_382))
        XCTAssertFalse(BillSearchTerm.matchesAmount("24", cents: 24_382))
        XCTAssertFalse(BillSearchTerm.matchesAmount("243.", cents: 24_382))
        XCTAssertFalse(BillSearchTerm.matchesAmount("1.2.3", cents: 123))
        XCTAssertFalse(BillSearchTerm.matchesAmount("午饭", cents: 1_610))
        let day = Dates.parse("2026-11-28")!
        for term in ["11月28日", "11月28", "11月28号", "11.28", "11-28", "11/28", "11月"] {
            XCTAssertTrue(BillSearchTerm.matchesDay(term, date: day), term)
        }
        for term in ["11月27日", "12月", "28", "2026", "11.", "午饭"] {
            XCTAssertFalse(BillSearchTerm.matchesDay(term, date: day), term)
        }
    }

    func testSearchInsideADrillDown() {
        let all = searchable.searchBills("", now: now, scope: nil)
        XCTAssertEqual(all, [])
        // 「麦」 and 「滴」 each hit one bill; a category drill-down keeps only its own.
        XCTAssertEqual(searchable.searchBills("麦", now: now, scope: HomeBillFilter(categories: ["交通"])).map(\.title), [])
        XCTAssertEqual(searchable.searchBills("滴", now: now, scope: HomeBillFilter(categories: ["交通"])).map(\.title), ["滴滴"])
        let window = DateInterval(start: at("2026-11-25 00:00:00"), end: at("2026-12-01 00:00:00"))
        XCTAssertEqual(searchable.searchBills("库", now: now, scope: HomeBillFilter(interval: window, categories: ["购物"])).map(\.title), [])
        XCTAssertEqual(searchable.searchBills("库", now: now, scope: HomeBillFilter(categories: ["购物"])).map(\.title), ["优衣库"])
        // Every drill-down narrows to what it shows: a date range, a 还能花 row's own bills.
        // A lone single category is ignored inside search.
        XCTAssertEqual(searchable.searchBills("麦", now: now, scope: HomeBillFilter(interval: window, category: "交通")).map(\.title), ["麦当劳"])
        let book = searchable
        let didi = book.entries.first { $0.title == "滴滴" }!.id
        XCTAssertEqual(book.searchBills("麦", now: now, scope: HomeBillFilter(entryIDs: [didi])).map(\.title), [])
        XCTAssertEqual(book.searchBills("滴", now: now, scope: HomeBillFilter(entryIDs: [didi])).map(\.title), ["滴滴"])
    }

    // MARK: Day line

    func testDayTitles() {
        XCTAssertEqual(HomeBillList.dayTitle(at("2026-11-30 00:00:00"), now: now), "今天")
        XCTAssertEqual(HomeBillList.dayTitle(at("2026-11-29 00:00:00"), now: now), "昨天")
        XCTAssertEqual(HomeBillList.dayTitle(at("2026-11-28 00:00:00"), now: now), "11月28日 周六")
        XCTAssertEqual(HomeBillList.dayTitle(at("2026-11-23 00:00:00"), now: now), "11月23日 周一")
        XCTAssertEqual(HomeBillList.dayTitle(at("2026-11-22 00:00:00"), now: now), "11月22日")
        XCTAssertEqual(HomeBillList.dayTitle(at("2025-12-31 00:00:00"), now: now), "12月31日")
    }

    // MARK: Pace

    func testPace() {
        XCTAssertEqual(HomePace.daily(available: 100_000, daysLeft: 3), 33_333)
        XCTAssertEqual(HomePace.daily(available: 100_001, daysLeft: 2), 50_001)
        XCTAssertEqual(HomePace.daily(available: -3_000, daysLeft: 10), -300)
        // 30-day period, 10 days left: day 21 today, 21 days elapsed.
        XCTAssertEqual(HomePace.burn(spent: 210_000, daysTotal: 30, daysLeft: 10), 10_000)
        XCTAssertEqual(HomePace.burn(spent: 0, daysTotal: 30, daysLeft: 10), 1)
        XCTAssertEqual(HomePace.burn(spent: 5_000, daysTotal: 30, daysLeft: 40), 5_000)
        XCTAssertEqual(HomePace.daysUntilSpent(available: 95_000, perDay: 10_000), 10)
        XCTAssertEqual(HomePace.daysUntilSpent(available: 100_000, perDay: 10_000), 10)
        // `daysLeft` counts today: the money must last the 9 days after it. Running out on the last day is on time (YHU-37).
        XCTAssertTrue(HomePace.isTight(available: 95_000, fast: true, daysUntilSpent: 8, daysLeft: 10))
        XCTAssertFalse(HomePace.isTight(available: 95_000, fast: true, daysUntilSpent: 9, daysLeft: 10))
        XCTAssertFalse(HomePace.isTight(available: 95_000, fast: true, daysUntilSpent: 10, daysLeft: 10))
        XCTAssertFalse(HomePace.isTight(available: 5_000, fast: true, daysUntilSpent: 1, daysLeft: 1))
        XCTAssertFalse(HomePace.isTight(available: 95_000, fast: false, daysUntilSpent: 9, daysLeft: 10))
        XCTAssertFalse(HomePace.isTight(available: 0, fast: true, daysUntilSpent: 0, daysLeft: 10))
    }

    // MARK: Edge branches

    func testMissingRecordedTimeFallsBackToTheBillDate() {
        // Both dated 15:00; the one without a recorded time sorts as if recorded at 15:00, after 14:00.
        let list = HomeBillList(ledger: ledger([
            bill("早记的", 1_000, "2026-11-30 15:00:00", id: "00000000-0000-0000-0000-0000000000FF", recorded: "2026-11-30 14:00:00"),
            bill("没记录时间", 1_000, "2026-11-30 15:00:00", id: "00000000-0000-0000-0000-000000000001"),
        ]), now: now, filter: nil)
        XCTAssertEqual(titles(list), [["没记录时间", "早记的"]])
    }

    func testDrillDownScopeKeepsIdsAndHalfOpenDates() {
        let first = bill("月初咖啡", 1_800, "2026-11-01 00:00:00", id: "00000000-0000-0000-0000-000000000021")
        let other = bill("月中咖啡", 1_800, "2026-11-15 10:00:00", id: "00000000-0000-0000-0000-000000000022")
        let next = bill("下月咖啡", 1_800, "2026-12-01 00:00:00", id: "00000000-0000-0000-0000-000000000023")
        let book = ledger([first, other, next])
        let november = DateInterval(start: at("2026-11-01 00:00:00"), end: at("2026-12-01 00:00:00"))
        let later = at("2026-12-05 12:00:00")
        // The start is included, the end is not; a conflicting single category is ignored inside search.
        XCTAssertEqual(book.searchBills("咖啡", now: later, scope: HomeBillFilter(interval: november, category: "交通", categories: ["餐饮"])).map(\.title),
                       ["月中咖啡", "月初咖啡"])
        XCTAssertEqual(book.searchBills("咖啡", now: later, scope: HomeBillFilter(categories: ["餐饮"], entryIDs: [first.id])).map(\.title), ["月初咖啡"])
        // Without a category set the ids and dates still narrow (a 还能花 row's bills).
        XCTAssertEqual(book.searchBills("咖啡", now: later, scope: HomeBillFilter(interval: november, entryIDs: [])).map(\.title), [])
        XCTAssertEqual(book.searchBills("咖啡", now: later, scope: HomeBillFilter(interval: november, entryIDs: [first.id, next.id])).map(\.title),
                       ["月初咖啡"])
    }

    func testSplitWithOnlyParticipantAmountsSettlesWhenTheRefundArrives() {
        var split = bill("老账本 AA", 30_000, "2026-11-28 19:00:00", id: "00000000-0000-0000-0000-000000000031")
        split.pendingRecovery = .split
        split.recoveryParticipants = [RecoveryParticipant(name: "小王", amount: 12_000), RecoveryParticipant(name: "小李", amount: 8_000)]
        var refund = bill("回款", 20_000, "2026-11-30 20:00:00", nature: .refund)
        refund.relatedEntryID = split.id
        let book = ledger([split, refund])
        XCTAssertEqual(book.billsAwaitingRecovery(now: at("2026-11-30 19:59:59")), [split.id])
        XCTAssertEqual(book.billsAwaitingRecovery(now: now), [])
    }

    func testPaceTruncatesBurnAndRoundsDaysUp() {
        // Day 21 of 30: 210,020 cents spent truncates to 10,000 a day; 90,005 left lasts 10 days, not 9.
        XCTAssertEqual(HomePace.burn(spent: 210_020, daysTotal: 30, daysLeft: 10), 10_000)
        XCTAssertEqual(HomePace.daysUntilSpent(available: 90_005, perDay: 10_000), 10)
    }
}
