import Foundation

/// Which bills a 首页 list shows when another page opens it with a preset (全景 drill-down, a category, a set of bills).
/// Every field left nil lets everything through.
public struct HomeBillFilter: Equatable, Sendable {
    public var interval: DateInterval?
    public var category: String?
    public var categories: Set<String>?
    public var entryIDs: Set<UUID>?

    public init(interval: DateInterval? = nil, category: String? = nil, categories: Set<String>? = nil, entryIDs: Set<UUID>? = nil) {
        self.interval = interval; self.category = category; self.categories = categories; self.entryIDs = entryIDs
    }

    /// `category` gives the bill's normalized category (a refund counts under the bill it refunds); it is
    /// only worked out once the cheap id and date checks pass and a category condition is set.
    func matches(_ entry: Entry, category: () -> String) -> Bool {
        guard entryIDs?.contains(entry.id) ?? true,
              interval.map({ $0.start <= entry.date && entry.date < $0.end }) ?? true else { return false }
        guard categories != nil || self.category != nil else { return true }
        let normalized = category()
        return (categories?.contains(normalized) ?? true) && (self.category.map { $0 == normalized } ?? true)
    }
}

/// 首页's bills by day, newest first, with each day's net and where its rows start (for the entrance stagger).
public struct HomeBillList: Equatable, Sendable {
    public struct Day: Identifiable, Equatable, Sendable {
        public var id: Date { day }
        public let day: Date
        public let entries: [Entry]
        public let net: Int64
        /// How many rows come before this day's first row.
        public let offset: Int
    }
    public let days: [Day]
    public let count: Int
    public let net: Int64

    /// Income minus spending (spending counts negative); transfers move money between the user's own accounts and count for nothing.
    public static func net(_ rows: [Entry]) -> Int64 {
        rows.reduce(0) { net, entry in
            guard !entry.nature.paired else { return net }
            return net + (entry.nature.inflow ? entry.amount : -entry.amount)
        }
    }

    /// Newest first; bills on the same date by when they were recorded, then by id so the order never flickers.
    public static func newestFirst(_ a: Entry, _ b: Entry) -> Bool {
        // Same order as comparing (date, recorded, id) tuples; the id string is only built on a full tie.
        if a.date != b.date { return a.date > b.date }
        let recordedA = a.recordedAt ?? a.date, recordedB = b.recordedAt ?? b.date
        if recordedA != recordedB { return recordedA > recordedB }
        return a.id.uuidString > b.id.uuidString
    }

    /// Bills dated up to `now`, not deleted, passing `filter` and `include` (a demo ledger's hidden sample rows).
    public init(ledger: Ledger, now: Date, filter: HomeBillFilter?, include: (Entry) -> Bool = { _ in true }) {
        let lookup = if filter?.category != nil || filter?.categories != nil {
            Dictionary(uniqueKeysWithValues: ledger.entries.map { ($0.id, $0) })
        } else {
            nil as [UUID: Entry]?
        }
        let rows = ledger.activeEntries.filter { entry in
            guard entry.date <= now, include(entry) else { return false }
            guard let filter else { return true }
            return filter.matches(entry) { ledger.normalizedCategory(for: entry, entriesByID: lookup).category }
        }.sorted(by: Self.newestFirst)
        // Rows are already newest first, so a day is a run of rows; the calendar is asked once per day, not per row.
        var result: [Day] = []
        var offset = 0, start = 0
        var day = Date.distantFuture, dayEnd = Date.distantFuture
        func close(_ end: Int) {
            guard end > start else { return }
            let entries = Array(rows[start..<end])
            result.append(Day(day: day, entries: entries, net: Self.net(entries), offset: offset))
            offset += entries.count
        }
        for (index, entry) in rows.enumerated() where !(entry.date >= day && entry.date < dayEnd) {
            close(index)
            start = index
            day = Dates.day(entry.date)
            dayEnd = Dates.addDays(1, to: day)
        }
        close(rows.count)
        days = result
        count = rows.count
        net = Self.net(rows)
    }

    /// The day line: 今天 / 昨天 / a date, with the weekday for the six days before yesterday.
    public static func dayTitle(_ day: Date, now: Date) -> String {
        let label = ManualBookkeeping.dayLabel(day, now: now)
        guard day < Dates.day(Dates.addDays(-1, to: now)),
              day >= Dates.day(Dates.addDays(-7, to: now)) else { return label }
        let weekday = Dates.calendar.component(.weekday, from: day)
        let days = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        return label + " " + days[weekday - 1]
    }
}

public extension Ledger {
    /// Bills marked 待报销 / 待 AA whose refunds so far (dated up to `now`) still fall short of what is owed back.
    func billsAwaitingRecovery(now: Date) -> Set<UUID> {
        billsAwaitingRecovery(receipts: EntryRecovery.receiptsByBill(in: self, now: now))
    }

    internal func billsAwaitingRecovery(receipts: [UUID: [Entry]]) -> Set<UUID> {
        return Set(activeEntries.filter {
            $0.pendingRecovery != nil && EntryRecovery.pendingAmount(for: $0) > (receipts[$0.id] ?? []).reduce(0) { $0 + $1.amount }
        }.map(\.id))
    }

    /// Search inside a drill-down (a category from 全景, a row of 还能花): the same matches as
    /// `searchBills`, kept to the bills the drill-down shows.
    func searchBills(_ query: String, now: Date, scope: HomeBillFilter?) -> [Entry] {
        let results = searchBills(query, now: now)
        guard let scope else { return results }
        // The single `category` is a ledger-page leftover; inside search only the set counts.
        let within = HomeBillFilter(interval: scope.interval, categories: scope.categories, entryIDs: scope.entryIDs)
        return results.filter { entry in within.matches(entry) { normalizedCategory(for: entry).category } }
    }
}

/// 首页 hero's pace: what is left per day, and when spending at today's rate runs out.
public enum HomePace {
    /// What is left, spread evenly over the days left.
    public static func daily(available: Int64, daysLeft: Int) -> Int64 {
        Int64((Double(available) / Double(daysLeft)).rounded())
    }

    /// Spending per elapsed day so far (today counts), never below one cent.
    public static func burn(spent: Int64, daysTotal: Int, daysLeft: Int) -> Int64 {
        let elapsed = max(1, daysTotal - daysLeft + 1)
        return max(1, spent / Int64(elapsed))
    }

    /// Whole days until `available` is gone at `perDay`, rounded up.
    public static func daysUntilSpent(available: Int64, perDay: Int64) -> Int {
        Int((Double(available) / Double(perDay)).rounded(.up))
    }

    /// 照这个速度会提前花完: money is left, the water bar says spending runs fast, and it runs out before the period ends.
    public static func isTight(available: Int64, fast: Bool, daysUntilSpent: Int, daysLeft: Int) -> Bool {
        available > 0 && fast && daysUntilSpent < daysLeft
    }
}
