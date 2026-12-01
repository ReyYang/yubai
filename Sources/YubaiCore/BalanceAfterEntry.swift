import Foundation

/// 编辑账单 · 记完余额: each account's balance right after this bill, walking bills in `EntryOrder`
/// (oldest first) so the numbers read down the home list one into the next. The last bill's value is the
/// account's balance now (`Finance.balance`).
public enum BalanceAfterEntry {
    public struct Line: Equatable, Sendable {
        public let accountID: UUID
        public let accountName: String
        public let balance: Int64
        /// A credit account below zero: shown as 记完欠 with the amount owed.
        public var owes: Bool { kind == .credit && balance < 0 }
        let kind: AccountKind
    }

    /// `entry` may be an unsaved draft of a saved bill (same id); it stands in for the saved one, so the line
    /// follows the draft's amount, account and date. A paired bill (transfer, repayment…) gives one line per side.
    /// No line for an account that is gone or archived, or for a bill from before the account's opening balance.
    /// Like `Finance.balance`, a bill that has not posted by `now` is left out, unless this bill itself is later.
    public static func lines(for entry: Entry, in ledger: Ledger, now: Date = Dates.now, calendar: Calendar = Dates.calendar) -> [Line] {
        var ids = [entry.accountID]
        if entry.nature.paired, let other = entry.otherAccountID, other != entry.accountID { ids.append(other) }
        return ids.compactMap { id in
            guard let account = ledger.accounts.first(where: { $0.id == id && !$0.archived }) else { return nil }
            let posting = entry.postingDate(for: id)
            guard account.includes(entry, posting: posting) else { return nil }
            let target = key(entry, account: id, calendar: calendar)
            let dayStart = target.day, dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
            let asOf = max(now, posting)
            var balance = account.anchorBalance
            for other in ledger.entries where other.id != entry.id && other.deletedAt == nil {
                guard other.accountID == id || (other.nature.paired && other.otherAccountID == id) else { continue }
                let date = other.postingDate(for: id)
                guard date <= asOf, date < dayEnd, account.includes(other, posting: date) else { continue }
                // Earlier days count whole; only the bill's own day needs the full order.
                guard date < dayStart || key(other, account: id, calendar: calendar) < target else { continue }
                balance += other.delta(for: id)
            }
            balance += entry.delta(for: id)
            return Line(accountID: id, accountName: account.name, balance: balance, kind: account.kind)
        }
    }

    /// The list order, read at the date this bill posts to `account` (a transfer's far side can post later).
    private static func key(_ entry: Entry, account: UUID, calendar: Calendar) -> EntryOrder.Key {
        let posting = entry.postingDate(for: account)
        return EntryOrder.Key(day: calendar.startOfDay(for: posting), recorded: entry.recordedAt ?? posting, date: posting, id: entry.id)
    }
}
