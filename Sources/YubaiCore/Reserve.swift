import Foundation

public struct CycleCover: Codable, Equatable, Sendable, Identifiable {
    public enum Source: String, Codable, Sendable { case saveLess, fromReserve }
    public var id: UUID; public var cycleStart: Date; public var date: Date; public var source: Source; public var amount: Int64
    public init(id: UUID = UUID(), cycleStart: Date, date: Date, source: Source, amount: Int64) {
        self.id = id; self.cycleStart = cycleStart; self.date = date; self.source = source; self.amount = amount
    }
}
public struct ReserveAdjustment: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID; public var date: Date; public var delta: Int64
    /// Older adjustments were already included in the stored base.
    var appliedToSavings: Bool?
    public init(id: UUID = UUID(), date: Date, delta: Int64) { self.id = id; self.date = date; self.delta = delta }
}
extension Ledger {
    func effectiveSavingTarget(_ rule: Int64, cycleStart: Date, now: Date) -> Int64 {
        let released = savingsTransfers.filter { $0.direction == .take && $0.date <= now && abs($0.cycleStart.timeIntervalSince(cycleStart)) <= 36 * 3600 }.reduce(Int64(0)) { $0 + $1.fromSetAside }
        return max(0, rule - released - cycleCovers.filter { $0.source == .saveLess && $0.date <= now && abs($0.cycleStart.timeIntervalSince(cycleStart)) <= 36 * 3600 }
            .reduce(0) { $0 + $1.amount })
    }
}
public enum Overspend {
    public struct Options: Equatable, Sendable {
        public var overBy: Int64; public var daysLeft: Int; public var level: Int64; public var cushion: Int64
        public var maxSaveLess: Int64; public var maxFromReserve: Int64; public var cycleStart: Date = .distantPast
    }
    public struct Preview: Equatable, Sendable {
        public var before: Int64; public var after: Int64; public var availableAfter: Int64
    }
    public static func options(_ ledger: Ledger, now: Date) -> Options? {
        let funds = Finance.funds(ledger, now: now)
        guard funds.spendable.offersFormula, funds.spendable.deficit > 0 else { return nil }
        let days = max(1, funds.horizonDays + 1), over = funds.spendable.deficit
        return Options(overBy: over, daysLeft: days, level: over, cushion: over,
                       maxSaveLess: 0, maxFromReserve: max(0, funds.fixedSavingsTotal), cycleStart: funds.cycleStart)
    }
    public static func preview(_ ledger: Ledger, source: CycleCover.Source, amount: Int64, now: Date) -> Preview {
        let funds = Finance.funds(ledger, now: now)
        let before = source == .saveLess ? funds.savingTarget : ledger.fixedSavingsTotal(now: now)
        var projected = ledger
        projected.cycleCovers.append(CycleCover(cycleStart: funds.cycleStart, date: now, source: source, amount: amount))
        return Preview(before: before, after: before - amount, availableAfter: Finance.funds(projected, now: now).available)
    }
    public static func cover(_ ledger: inout Ledger, source: CycleCover.Source, amount: Int64, now: Date) throws {
        let funds = Finance.funds(ledger, now: now)
        let maximum = source == .saveLess ? funds.savingTarget : ledger.fixedSavingsTotal(now: now)
        guard amount > 0, amount <= Money.limit, amount <= maximum else {
            throw YubaiError.invalid(source == .fromReserve ? "存着的钱不够。" : "攒钱的金额或周期无效。")
        }
        var next = ledger
        next.cycleCovers.append(CycleCover(cycleStart: funds.cycleStart, date: now, source: source, amount: amount))
        try next.validate(); ledger = next
    }
}
public struct BigPurchase: Equatable, Sendable {
    public var days: Int; public var availableAfter: Int64; public var tight: Bool
    public var reserveBefore: Int64; public var reserveAfter: Int64; public var canUseReserve: Bool
}
extension Finance {
    public static func bigPurchase(_ ledger: Ledger, amount: Int64, now: Date) -> BigPurchase? {
        let value = spendableBreakdown(ledger, now: now)
        let periodReference = value.offersFormula ? max(0, value.budget) / Int64(value.daysTotal) : 0
        let ref = periodReference > 0 ? periodReference : estimatedDailyLiving(ledger, now: now)
        guard ref > 0, amount > 7 * ref else { return nil }
        let after = value.rawR - amount, reserve = ledger.fixedSavingsTotal(now: now)
        let fillAfter = value.budget > 0 ? Double(value.spent + amount) / Double(value.budget) : 1
        return BigPurchase(days: Int((Double(amount) / Double(ref)).rounded()), availableAfter: max(0, after),
                           tight: after < 0 || fillAfter - (value.waterBar?.tick ?? 0) > 0.15,
                           reserveBefore: reserve, reserveAfter: reserve - amount, canUseReserve: amount <= reserve)

    }
}
public struct ReserveLine: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable { case monthly(cycleStart: Date, pending: Bool), leftover, income(UUID), purchase(UUID), cover(UUID), adjust, transfer(UUID, SavingsTransfer.Direction) }
    // Structural rows use kind for the App's labels; title carries an original
    // entry's displayTitle. Core does not duplicate those presentation strings.
    public var id: String; public var date: Date; public var title: String; public var amount: Int64; public var kind: Kind
    public var paybackID: UUID? = nil
}
public struct ReserveOverview: Equatable, Sendable {
    public var total: Int64; public var setAside: Int64; public var lines: [ReserveLine]
}
public enum Reserve {
    static let openingLineID = "opening"
    public static func overview(_ ledger: Ledger, now: Date) -> ReserveOverview {
        let funds = Finance.funds(ledger, now: now)
        let setAside = funds.savingTarget
        var lines: [ReserveLine] = []
        var paidByCycle: [Date: Int64] = [:]
        for payback in ledger.reservePaybacks ?? [] {
            for payment in payback.payments ?? [] where payment.date <= now {
                paidByCycle[payment.cycleStart, default: 0] += payment.amount
                lines.append(ReserveLine(id: "payback:" + payback.id.uuidString + ":" + String(payment.cycleStart.timeIntervalSince1970),
                    date: payment.cycleStart, title: "", amount: payment.amount, kind: .monthly(cycleStart: payment.cycleStart, pending: false), paybackID: payback.id))
            }
        }
        let leftoverTransferIDs = Set(ledger.savingHistory.compactMap(\.leftoverTransferID))
        for cycle in ledger.savingHistory where Dates.addDays(1, to: cycle.cycleEnd) <= now {
            let key = String(cycle.cycleStart.timeIntervalSince1970)
            let released = ledger.savingsTransfers.filter { $0.direction == .take && $0.date <= now && abs($0.cycleStart.timeIntervalSince(cycle.cycleStart)) <= 36 * 3600 }.reduce(Int64(0)) { $0 + $1.fromSetAside }
            let monthly = cycle.savedAtClose + released - paidByCycle[cycle.cycleStart, default: 0]
            if monthly != 0 {
                lines.append(ReserveLine(id: "monthly:" + key, date: cycle.cycleStart, title: "", amount: monthly,
                                         kind: .monthly(cycleStart: cycle.cycleStart, pending: false)))
            }
            if let truncated = cycle.reserveTruncated, truncated > 0 {
                let month = Dates.calendar.component(.month, from: cycle.cycleStart)
                lines.append(ReserveLine(id: "truncated:" + key, date: Dates.addDays(1, to: cycle.cycleEnd),
                                         title: "\(month) 月结期冲抵", amount: -truncated, kind: .adjust))
            }
            if cycle.leftover != 0 && cycle.leftoverTransferID == nil {
                lines.append(ReserveLine(id: "leftover:" + key, date: Dates.addDays(1, to: cycle.cycleEnd), title: "", amount: cycle.leftover, kind: .leftover))
            }
        }
        let paybacks = paybackAmounts(ledger, cycleStart: funds.cycleStart, now: now)
        // The withdrawal already has its own negative line. Keep its released
        // target portion in the original deposit line, rather than counting it twice.
        let released = ledger.savingsTransfers.filter { $0.direction == .take && $0.date <= now && abs($0.cycleStart.timeIntervalSince(funds.cycleStart)) <= 36 * 3600 }.reduce(Int64(0)) { $0 + $1.fromSetAside }
        let recordedSetAside = setAside + released
        var pendingPayback = min(recordedSetAside, paybacks.reduce(0) { $0 + $1.amount })
        let monthly = recordedSetAside - pendingPayback
        for row in paybacks {
            let amount = min(pendingPayback, row.amount); pendingPayback -= amount
            if amount > 0 {
                lines.append(ReserveLine(id: "pending:" + row.id.uuidString, date: funds.cycleStart, title: "", amount: amount, kind: .monthly(cycleStart: funds.cycleStart, pending: true), paybackID: row.id))
            }
        }
        if monthly > 0 {
            lines.append(ReserveLine(id: "pending", date: funds.cycleStart, title: "", amount: monthly,
                                     kind: .monthly(cycleStart: funds.cycleStart, pending: true)))
        }
        let accounts = Dictionary(uniqueKeysWithValues: ledger.accounts.map { ($0.id, $0) })
        let reserveIDs = Set(ledger.entries.filter { $0.deletedAt == nil && $0.fromReserve }.map(\.id))
        for entry in ledger.entries where entry.deletedAt == nil {
            if let posting = ledger.fixedSavingsPosting(for: entry, accountsByID: accounts, now: now),
               posting.account.includesInSavings(entry, posting: posting.date) {
                let prefix = entry.nature == .income ? "income:" : "deposit:"
                lines.append(ReserveLine(id: prefix + entry.id.uuidString, date: posting.date,
                    title: entry.specificName(), amount: entry.amount, kind: .income(entry.id)))
            }
            guard entry.date <= now else { continue }
            if entry.nature == .expense && entry.fromReserve {
                lines.append(ReserveLine(id: "purchase:" + entry.id.uuidString, date: entry.date, title: entry.specificName(), amount: -entry.amount, kind: .purchase(entry.id)))
            } else if let posting = ledger.investmentBuyPosting(for: entry, accountsByID: accounts, now: now),
                      posting.account.includesInSavings(entry, posting: posting.date) {
                lines.append(ReserveLine(id: "purchase:" + entry.id.uuidString, date: posting.date, title: entry.specificName(), amount: -entry.amount, kind: .purchase(entry.id)))
            } else if entry.nature == .refund, let original = entry.relatedEntryID, reserveIDs.contains(original) {
                lines.append(ReserveLine(id: "refund:" + entry.id.uuidString, date: entry.date, title: entry.specificName(), amount: entry.amount, kind: .purchase(original)))
            }
        }
        for receipt in EntryRecovery.reserveReceipts(in: ledger, now: now) {
            lines.append(ReserveLine(id: "recovery:" + receipt.id.uuidString, date: receipt.date,
                                     title: receipt.specificName(), amount: receipt.amount, kind: .income(receipt.id)))
        }
        for cover in ledger.cycleCovers where cover.source == .fromReserve && cover.date <= now {
            lines.append(ReserveLine(id: "cover:" + cover.id.uuidString, date: cover.date, title: "", amount: -cover.amount, kind: .cover(cover.id)))
        }
        for transfer in ledger.savingsTransfers where transfer.date <= now {
            let isLeftover = leftoverTransferIDs.contains(transfer.id)
            lines.append(ReserveLine(id: "transfer:" + transfer.id.uuidString, date: transfer.date,
                                     title: isLeftover ? "上期多剩" : "",
                                     amount: transfer.direction == .take ? -transfer.amount : transfer.amount,
                                     kind: .transfer(transfer.id, transfer.direction)))
        }
        for carry in ledger.carryReleases where carry.date <= now {
            lines.append(ReserveLine(id: "carry:" + carry.id.uuidString, date: carry.date, title: "上期留下", amount: -carry.amount, kind: .leftover))
        }
        for adjustment in ledger.reserveAdjustments where adjustment.date <= now {
            lines.append(ReserveLine(id: "adjust:" + adjustment.id.uuidString, date: adjustment.date, title: "", amount: adjustment.delta, kind: .adjust))
        }
        // YHU-33: the opening amount (and anything the lines above cannot itemize) gets its own row,
        // so the recorded rows always add up to 存着.
        let saved = ledger.fixedSavingsTotal(now: now)
        // Pending rows carry this cycle's set-aside (not 存着 yet) plus the released part of a legacy take.
        let itemized = lines.reduce(Int64(0)) { $0 + $1.amount } - setAside
        if saved != itemized {
            let firstOpening = ledger.accounts.map(\.savingsBaseline).filter { $0.timeIntervalSince1970 > -2_208_988_800 }.min()
            let date = ([firstOpening].compactMap { $0 } + lines.map(\.date) + [now]).min()!
            lines.append(ReserveLine(id: openingLineID, date: date, title: "期初", amount: saved - itemized, kind: .adjust))
        }
        return ReserveOverview(total: saved + setAside, setAside: setAside,
                               lines: lines.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date })
    }
    public static func setTotal(_ total: Int64, in ledger: inout Ledger, now: Date) {
        let before = ledger.fixedSavingsTotal(now: now)
        let adjustmentCount = ledger.reserveAdjustments.count
        ledger.setFixedSavingsTotal(total, now: now)
        let delta = ledger.fixedSavingsTotal(now: now) - before
        if delta != 0, ledger.reserveAdjustments.count == adjustmentCount {
            ledger.reserveAdjustments.append(ReserveAdjustment(date: now, delta: delta))
        }
    }
    public static func suggestedMonthly(_ ledger: Ledger, now: Date) -> (average: Int64, suggestion: Int64)? {
        let cycles = Finance.completedCycles(ledger, now: now, limit: 3)
        guard cycles.count == 3 else { return nil }
        let total = cycles.reduce(Int64(0)) { total, interval in
            let flow = Finance.cashFlow(ledger, during: interval)
            return total + flow.income - flow.spending
        }
        let average = total / Int64(cycles.count)
        return (average, max(0, average) / 10_000 * 10_000)
    }
}
