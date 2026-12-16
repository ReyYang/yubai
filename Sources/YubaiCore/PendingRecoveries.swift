import Foundation

public struct PendingRecoveries: Equatable, Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        public enum Source: Equatable, Sendable {
            case loan(person: String)
            case bill(Entry, recovery: EntryRecovery)
        }

        public let id: UUID
        public let source: Source
        public let outstanding: Int64
        public let date: Date
        public let daysOutstanding: Int

        fileprivate init(id: UUID, source: Source, outstanding: Int64, date: Date, now: Date) {
            self.id = id
            self.source = source
            self.outstanding = outstanding
            self.date = date
            daysOutstanding = max(0, Dates.calendar.dateComponents([.day], from: Dates.day(date), to: Dates.day(now)).day ?? 0)
        }
    }

    public let items: [Item]
    public let total: Int64

    /// Outstanding amounts in cents, ordered by the date they began waiting.
    public init(in ledger: Ledger, now: Date = Dates.now) {
        let borrowers = LendingOperations.borrowers(in: ledger, now: now)
        let loans = borrowers.values.compactMap { borrower -> Item? in
            guard let oldest = borrower.positions.first else { return nil }
            return Item(id: borrower.account.id, source: .loan(person: LendingOperations.trimmed(borrower.account.name)),
                        outstanding: borrower.outstanding, date: oldest.date, now: now)
        }
        let receipts = EntryRecovery.receiptsByBill(in: ledger, now: now)
        let billIDs = ledger.billsAwaitingRecovery(receipts: receipts)
        let bills = ledger.entries.compactMap { entry -> Item? in
            guard entry.date <= now, billIDs.contains(entry.id),
                  let recovery = EntryRecovery.status(for: entry, receipts: receipts[entry.id] ?? []) else { return nil }
            return Item(id: entry.id, source: .bill(entry, recovery: recovery), outstanding: recovery.remaining,
                        date: entry.date, now: now)
        }
        items = (loans + bills).sorted { first, second in
            first.date == second.date ? first.id.uuidString < second.id.uuidString : first.date < second.date
        }
        total = items.reduce(0) { $0 + $1.outstanding }
    }
}

public extension Ledger {
    /// User-facing accounts, including archived accounts for history.
    var visibleAccounts: [Account] { accounts.filter { $0.kind != .receivable } }
    /// YHU-34: the accounts in use: not archived and not a borrower's 借出待收. Reminders, checks and defaults read these.
    var activeVisibleAccounts: [Account] { accounts.filter { !$0.archived && $0.kind != .receivable } }
    /// 设置 › 账户 › 已归档: what can be brought back.
    var archivedAccounts: [Account] { accounts.filter { $0.archived && $0.kind != .receivable } }
    /// `id` when it names an account still in use; an archived or missing one gives nil, so callers fall back.
    func activeAccountID(_ id: UUID?) -> UUID? {
        guard let id, accounts.contains(where: { $0.id == id && !$0.archived }) else { return nil }
        return id
    }
}

public enum LendingOperations {
    /// Records a lend in cents, creating a receivable account for a new name.
    @discardableResult
    public static func lend(_ amount: Int64, from accountID: UUID, to person: String, in ledger: inout Ledger,
                            date: Date? = nil, now: Date = Dates.now) throws -> Entry {
        let person = trimmed(person)
        guard !person.isEmpty else { throw YubaiError.invalid("请输入借给谁。") }
        guard (1...Money.limit).contains(amount) else { throw YubaiError.invalid("请核对金额。") }
        let cash = try cashAccount(accountID, in: ledger)

        var next = ledger
        let key = nameKey(person)
        let receivable: Account
        let probe = Entry(date: date ?? now, amount: amount, nature: .lend, accountID: cash.id, title: person, category: "内部移动")
        // Reuse a same-name account only if it counts a lend on this date; otherwise a new one does, and borrowers merges by name.
        if let existing = next.accounts.first(where: { $0.kind == .receivable && nameKey($0.name) == key
            && $0.includes(probe, posting: probe.date) }) {
            receivable = existing
        } else {
            // A zero opening balance accommodates later backdated lends.
            receivable = Account(name: person, kind: .receivable, at: Date(timeIntervalSince1970: -2_208_988_800))
            next.accounts.append(receivable)
        }
        let entry = posting(amount, nature: .lend, cash: cash, receivable: receivable, date: date ?? now, now: now)
        next.entries.append(entry)
        try next.validate()
        ledger = next
        return entry
    }

    /// Records a full or partial recovery for the borrower identified by a loan item.
    @discardableResult
    public static func recover(_ amount: Int64, from receivableID: UUID, into accountID: UUID,
                               in ledger: inout Ledger, now: Date = Dates.now) throws -> [Entry] {
        let cash = try cashAccount(accountID, in: ledger)
        guard let receivable = ledger.accounts.first(where: { $0.id == receivableID && $0.kind == .receivable }),
              let borrower = borrowers(in: ledger, now: now)[nameKey(receivable.name)], borrower.outstanding > 0 else {
            throw YubaiError.invalid("这笔借款已收回，或借出待收账户已删除。")
        }
        guard (1...borrower.outstanding).contains(amount) else { throw YubaiError.invalid("请核对收回金额。") }

        var next = ledger
        var remaining = amount
        var entries: [Entry] = []
        for position in borrower.positions where remaining > 0 {
            var toRecover = min(remaining, position.outstanding)
            remaining -= toRecover
            while toRecover > 0 {
                let cents = min(toRecover, Money.limit)
                entries.append(posting(cents, nature: .loanRecovery, cash: cash, receivable: position.account,
                                       date: now, now: now))
                toRecover -= cents
            }
        }
        next.entries.append(contentsOf: entries)
        try next.validate()
        ledger = next
        return entries
    }

    fileprivate struct Borrower {
        let account: Account
        var positions: [Position]
        var outstanding: Int64 { positions.reduce(0) { $0 + $1.outstanding } }
    }

    fileprivate struct Position {
        let account: Account
        let outstanding: Int64
        let date: Date
    }

    fileprivate static func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func nameKey(_ name: String) -> String {
        trimmed(name).folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func cashAccount(_ id: UUID, in ledger: Ledger) throws -> Account {
        guard let account = ledger.accounts.first(where: { $0.id == id && $0.holdsCash && !$0.archived }) else {
            throw YubaiError.invalid("请选择现金或银行卡账户。")
        }
        return account
    }

    private static func posting(_ amount: Int64, nature: Nature, cash: Account, receivable: Account, date: Date, now: Date) -> Entry {
        var entry = Entry(date: date, amount: amount, nature: nature, accountID: cash.id,
                          title: trimmed(receivable.name), category: "内部移动")
        entry.otherAccountID = receivable.id
        // A save at the snapshot's timestamp happened logically after the snapshot.
        let followsAnchor = now == cash.anchorDate || now == receivable.anchorDate
        entry.recordedAt = followsAnchor ? now.addingTimeInterval(1) : now
        return entry
    }

    fileprivate static func borrowers(in ledger: Ledger, now: Date) -> [String: Borrower] {
        let accounts = ledger.accounts.filter { $0.kind == .receivable }
        guard !accounts.isEmpty else { return [:] }
        let accountIDs = Set(accounts.map(\.id))
        var entriesByAccount: [UUID: [Entry]] = [:]
        for entry in ledger.entries where entry.deletedAt == nil {
            if accountIDs.contains(entry.accountID) { entriesByAccount[entry.accountID, default: []].append(entry) }
            if entry.nature.paired, let other = entry.otherAccountID, accountIDs.contains(other) {
                entriesByAccount[other, default: []].append(entry)
            }
        }
        var borrowers: [String: Borrower] = [:]
        for account in accounts {
            let key = nameKey(account.name)
            if borrowers[key] == nil { borrowers[key] = Borrower(account: account, positions: []) }
            if let position = position(for: account, entries: entriesByAccount[account.id, default: []], now: now) {
                borrowers[key]?.positions.append(position)
            }
        }
        for key in Array(borrowers.keys) {
            borrowers[key]?.positions.sort { first, second in
                first.date == second.date ? first.account.id.uuidString < second.account.id.uuidString : first.date < second.date
            }
        }
        return borrowers
    }

    private static func position(for account: Account, entries: [Entry], now: Date) -> Position? {
        var balance = account.anchorBalance
        var credits: [(date: Date, amount: Int64, lend: Bool)] = []
        for entry in entries {
            let postingDate = entry.postingDate(for: account.id)
            guard postingDate <= now, account.includes(entry, posting: postingDate) else { continue }
            let delta = entry.delta(for: account.id)
            balance += delta
            if delta > 0 { credits.append((entry.date, delta, entry.nature == .lend)) }
        }
        guard balance > 0 else { return nil }

        // Recoveries use oldest principal first. Walk the credits from the newest
        // to find which ones make up the current balance.
        credits.sort { $0.date == $1.date ? !$0.lend && $1.lend : $0.date > $1.date }
        var remaining = balance
        var oldestCredit = account.anchorDate
        var oldestLend: Date?
        for credit in credits where remaining > 0 {
            remaining -= credit.amount
            oldestCredit = credit.date
            if credit.lend { oldestLend = credit.date }
        }
        return Position(account: account, outstanding: balance,
                        date: remaining > 0 ? account.anchorDate : (oldestLend ?? oldestCredit))
    }
}
