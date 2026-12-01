import Foundation

/// The one order every bill list uses, and the order a running balance walks in.
/// Days newest first; inside a day, the bill recorded last comes first. 记一笔 only picks a day, so a bill's own
/// time is either the moment it was saved or 0:00 and says nothing about order; imports carry no recording time
/// and use their own transaction time instead. Ties fall back to the bill's own time, then the id, so rows never swap.
public enum EntryOrder {
    public struct Key: Comparable, Sendable {
        let day: Date, recorded: Date, date: Date, id: UUID
        /// The id's string is only built on a full tie.
        public static func < (a: Key, b: Key) -> Bool {
            if a.day != b.day { return a.day < b.day }
            if a.recorded != b.recorded { return a.recorded < b.recorded }
            if a.date != b.date { return a.date < b.date }
            return a.id.uuidString < b.id.uuidString
        }
    }

    public static func key(_ entry: Entry, day: Date) -> Key {
        Key(day: day, recorded: entry.recordedAt ?? entry.date, date: entry.date, id: entry.id)
    }
    public static func key(_ entry: Entry, calendar: Calendar = Dates.calendar) -> Key {
        key(entry, day: calendar.startOfDay(for: entry.date))
    }

    /// Asks the calendar once per bill, not once per comparison.
    public static func newestFirst<S: Sequence>(_ entries: S, calendar: Calendar = Dates.calendar) -> [Entry] where S.Element == Entry {
        entries.map { (key($0, calendar: calendar), $0) }.sorted { $0.0 > $1.0 }.map(\.1)
    }

    public static func oldestFirst<S: Sequence>(_ entries: S, calendar: Calendar = Dates.calendar) -> [Entry] where S.Element == Entry {
        entries.map { (key($0, calendar: calendar), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
    }
}
