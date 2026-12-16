import Foundation

public enum Reconciliation {
    public static let unitemizedTitle = "没细记" // Historical records retain their original meaning.
    public static let staleDays = 30
    public struct Gap: Equatable, Sendable { public var lastRecorded: Date; public var days: Int; public var from: Date; public var through: Date }
    public struct Row: Equatable, Sendable, Identifiable { public var id: UUID; public var name: String; public var book: Int64 }
    public struct Result: Equatable, Sendable {
        public var missing: Int64; public var from: Date; public var through: Date
        public var spendableAfter: SpendableBreakdown
        public var changesSpendable: Bool { missing != 0 }
    }
    public struct Mismatch: Equatable, Sendable {
        public var lastReconciledAt: Date
        public var id: String { "balanceMismatch:" + Dates.text(lastReconciledAt) }
    }
    public static func gap(in ledger: Ledger, now: Date, minimumDays: Int = 3) -> Gap? {
        guard let latest = ledger.entries.lazy.filter({ $0.deletedAt == nil && $0.kind != .adjustment && $0.date <= now }).map(\.date).max() else { return nil }
        let last = Dates.day(latest), today = Dates.day(now)
        let days = Dates.calendar.dateComponents([.day], from: last, to: today).day ?? 0
        let accounts = ledger.accounts.filter { !$0.archived && $0.holdsCash }
        guard days >= minimumDays, !accounts.allSatisfy({ $0.anchorDate > latest }) else { return nil }
        return Gap(lastRecorded: last, days: days, from: Dates.addDays(1, to: last), through: today)
    }
    private static func cashAccounts(in ledger: Ledger) -> [Account] {
        ledger.accounts.filter { !$0.archived && $0.holdsCash }
    }
    public static func rows(in ledger: Ledger, now: Date) -> [Row] {
        cashAccounts(in: ledger).map { Row(id: $0.id, name: $0.name, book: Finance.balance($0, in: ledger, at: now)) }
    }
    public static func mismatch(in ledger: Ledger, now: Date) -> Mismatch? {
        let accounts = cashAccounts(in: ledger)
        guard !accounts.isEmpty, !ledger.entries.isEmpty else { return nil }
        let last = ledger.lastReconciledAt ?? accounts.filter { $0.reconciled && $0.hasOpeningBalance }.map(\.anchorDate).max()
        guard let last,
              (Dates.calendar.dateComponents([.day], from: Dates.day(last), to: Dates.day(now)).day ?? 0) >= staleDays else { return nil }
        return Mismatch(lastReconciledAt: last)
    }
    public static func preview(_ ledger: Ledger, actual: [UUID: Int64], now: Date) -> Result {
        let rows = rows(in: ledger, now: now)
        let missing = rows.reduce(Int64(0)) { total, row in total + (actual[row.id].map { row.book - $0 } ?? 0) }
        let projected = reconciled(ledger, rows: rows, actual: actual, now: now).ledger
        return Result(missing: missing, from: gap(in: ledger, now: now)?.from ?? Dates.day(now),
                      through: Dates.day(now), spendableAfter: Finance.spendableBreakdown(projected, now: now))
    }
    @discardableResult public static func apply(_ ledger: inout Ledger, actual: [UUID: Int64], now: Date) throws -> [UUID] {
        let rows = rows(in: ledger, now: now), ids = Set(rows.map(\.id))
        guard !actual.isEmpty, actual.keys.allSatisfy({ ids.contains($0) }), actual.values.allSatisfy({ (-Money.limit...Money.limit).contains($0) }) else { throw YubaiError.invalid("账户信息无效。") }
        let result = reconciled(ledger, rows: rows, actual: actual, now: now)
        try result.ledger.validate()
        ledger = result.ledger
        return result.added
    }
    private static func reconciled(_ ledger: Ledger, rows: [Row], actual: [UUID: Int64], now: Date) -> (ledger: Ledger, added: [UUID]) {
        guard rows.contains(where: { actual[$0.id] != nil }) else { return (ledger, []) }
        var next = ledger, added: [UUID] = []
        for row in rows {
            guard let value = actual[row.id] else { continue }
            if row.book != value {
                var entry = Entry(date: now, amount: abs(row.book - value), nature: row.book > value ? .adjustmentOut : .adjustmentIn,
                                  accountID: row.id, title: "调整")
                entry.source = "对余额"; entry.recordedAt = now
                next.entries.append(entry); added.append(entry.id)
            }
            let index = next.accounts.firstIndex { $0.id == row.id }!
            next.accounts[index].freezeSavingsBaseline()
            next.accounts[index].anchorBalance = value; next.accounts[index].anchorDate = now; next.accounts[index].reconciled = true
        }
        next.lastReconciledAt = now; next.updatedAt = max(next.updatedAt, now)
        return (next, added)
    }

    @discardableResult
    public static func reconcileAccount(_ ledger: inout Ledger, accountID: UUID, actualBalance: Int64, now: Date) throws -> Entry? {
        guard let index = ledger.accounts.firstIndex(where: { $0.id == accountID && !$0.archived && $0.kind != .investment }),
              (-Money.limit...Money.limit).contains(actualBalance) else { throw YubaiError.invalid("账户信息无效。") }
        let account = ledger.accounts[index]
        var next = ledger
        var adjustment: Entry?
        switch account.kind {
        case .cash, .bank:
            let id = try apply(&next, actual: [accountID: actualBalance], now: now).first
            adjustment = id.flatMap { id in next.entries.first { $0.id == id } }
        case .credit, .receivable:
            let book = Finance.balance(account, in: ledger, at: now)
            if book != actualBalance {
                var entry = Entry(date: now, amount: abs(book - actualBalance),
                                  nature: book > actualBalance ? .adjustmentOut : .adjustmentIn,
                                  accountID: accountID, title: "调整")
                entry.source = "账户校准"
                entry.recordedAt = now
                next.entries.append(entry)
                adjustment = entry
            }
            next.accounts[index].freezeSavingsBaseline()
            next.accounts[index].anchorBalance = actualBalance
            next.accounts[index].anchorDate = now
            next.accounts[index].reconciled = true
            next.updatedAt = max(next.updatedAt, now)
        case .investment:
            throw YubaiError.invalid("账户信息无效。")
        }
        for index in next.cards.indices where next.cards[index].action == .reconcileAccount(accountID) {
            if next.cards[index].dismissedAt == nil { next.cards[index].dismissedAt = now }
        }
        try next.validate()
        ledger = next
        return adjustment
    }

    /// YHU-34: a 调整 is the gap the person's checked balance closed, so the account's anchor and that row move together.
    /// Deleting the 调整 of the latest check puts the balance back to what the book said; restoring it applies the check
    /// again. An older 调整 sits under a later check, which already fixed the balance, so only its history moves.
    static func syncAnchor(with adjustment: Entry, restoring: Bool, in ledger: inout Ledger) {
        guard adjustment.kind == .adjustment,
              let index = ledger.accounts.firstIndex(where: { $0.id == adjustment.accountID }),
              abs(ledger.accounts[index].anchorDate.timeIntervalSince(adjustment.date)) < 1 else { return }
        let delta = adjustment.delta(for: adjustment.accountID)
        ledger.accounts[index].anchorBalance += restoring ? delta : -delta
    }

    @discardableResult
    public static func revalueInvestment(_ ledger: inout Ledger, accountID: UUID, newValue: Int64, now: Date) throws -> Int64 {
        guard let index = ledger.accounts.firstIndex(where: { $0.id == accountID && !$0.archived && $0.kind == .investment }),
              (0...Money.limit).contains(newValue) else { throw YubaiError.invalid("投资金额无效。") }
        let previous = Finance.balance(ledger.accounts[index], in: ledger, at: now)
        var next = ledger
        next.accounts[index].anchorBalance = newValue
        next.accounts[index].anchorDate = now
        next.accounts[index].reconciled = true
        next.updatedAt = max(next.updatedAt, now)
        try next.validate()
        ledger = next
        return newValue - previous
    }

}
