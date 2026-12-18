import Foundation

public enum ReserveWithdrawal: Codable, Equatable, Sendable, Hashable {
    case purchase(UUID), cover(UUID), transfer(UUID), cycleShortfall(Date)
}
public struct ReservePaybackPayment: Codable, Equatable, Sendable {
    public var cycleStart: Date
    public var date: Date
    public var amount: Int64
}
/// A nil cycle count records the user's one-time decision not to pay back.
public struct ReservePayback: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var withdrawal: ReserveWithdrawal
    public var amount: Int64
    public var decidedAt: Date
    public var start: Date
    public var cycles: Int?
    public var payments: [ReservePaybackPayment]?
    /// YHU-33: set when the make-up stops being due — its cycles ran out (the unsaved rest returns as that
    /// cycle's shortfall) or the user gave it up. Nil for active rows and older ledgers.
    public var closedAt: Date?
    func isActive(at now: Date) -> Bool { cycles != nil && decidedAt <= now && closedAt.map { $0 > now } ?? true }
}
public struct ReservePaybackOffer: Equatable, Sendable, Identifiable {
    public var id: ReserveWithdrawal { withdrawal }
    public var withdrawal: ReserveWithdrawal
    public var title: String
    public var date: Date
    public var amount: Int64
}
public struct ReservePaybackProgress: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var withdrawal: ReserveWithdrawal
    public var amount: Int64
    public var paid: Int64
    public var remaining: Int64
    public var thisCycle: Int64
    public var completed: Bool
}
extension Reserve {
    /// Every withdrawal from 存着 still owed back, net of later put-backs (YHU-33).
    static func withdrawals(_ ledger: Ledger, now: Date) -> [ReservePaybackOffer] {
        var refunds: [UUID: Int64] = [:]
        for entry in ledger.entries where entry.deletedAt == nil && entry.nature == .refund && entry.date <= now {
            if let id = entry.relatedEntryID { refunds[id, default: 0] += entry.amount }
        }
        var result = ledger.entries.compactMap { entry -> ReservePaybackOffer? in
            guard entry.deletedAt == nil, entry.nature == .expense, entry.fromReserve, entry.date <= now else { return nil }
            let amount = max(0, entry.amount - refunds[entry.id, default: 0])
            guard amount > 0 else { return nil }
            return ReservePaybackOffer(withdrawal: .purchase(entry.id), title: entry.specificName(), date: entry.date, amount: amount)
        }
        result += ledger.cycleCovers.filter { $0.source == .fromReserve && $0.date <= now }.map {
            ReservePaybackOffer(withdrawal: .cover($0.id), title: "", date: $0.date, amount: $0.amount)
        }
        result += ledger.savingsTransfers.filter { $0.direction == .take && $0.date <= now }.map {
            ReservePaybackOffer(withdrawal: .transfer($0.id), title: "", date: $0.date, amount: $0.amount)
        }
        result = netted(result, in: ledger, now: now)
        let today = Dates.day(now)
        result += ledger.savingHistory.compactMap { cycle -> ReservePaybackOffer? in
            guard cycle.cycleEnd < today, let shortfall = cycle.shortfall, shortfall > 0 else { return nil }
            return ReservePaybackOffer(withdrawal: .cycleShortfall(cycle.cycleStart), title: "",
                                       date: Dates.addDays(1, to: cycle.cycleEnd), amount: shortfall)
        }
        return result.sorted { $0.date == $1.date ? String(describing: $0.id) < String(describing: $1.id) : $0.date > $1.date }
    }
    /// YHU-33: a put-back made in the withdrawal's cycle or later (manual 存进去, 上期多剩 · 并进存着) pays it
    /// back first-in first-out, so neither the payday question nor an accepted make-up asks for it again.
    /// A withdrawal only takes put-backs made while it was still open (before it was forgiven, declined or its
    /// make-up closed), and never more than what its make-up has not yet paid at a close, so a settled
    /// withdrawal neither swallows later put-backs nor hands back ones it already used.
    /// Put-backs that answered a payday question are left out.
    private static func netted(_ items: [ReservePaybackOffer], in ledger: Ledger, now: Date) -> [ReservePaybackOffer] {
        let answerTransfers = Set(ledger.savingsTopupDecisions.compactMap(\.transferID))
        var deposits = ledger.savingsTransfers
            .filter { $0.direction == .putBack && $0.date <= now && !answerTransfers.contains($0.id) }
            .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
            .map { (date: $0.date, cycleStart: $0.cycleStart, left: $0.amount) }
        guard !deposits.isEmpty, !items.isEmpty else { return items }
        var settledAt: [ReserveWithdrawal: Date] = [:]
        func settle(_ withdrawal: ReserveWithdrawal, at date: Date) {
            settledAt[withdrawal] = min(settledAt[withdrawal] ?? date, date)
        }
        for decision in ledger.savingsTopupDecisions { decision.withdrawals.forEach { settle($0, at: decision.date) } }
        var paid: [ReserveWithdrawal: Int64] = [:]
        for row in ledger.reservePaybacks ?? [] {
            if row.cycles == nil { settle(row.withdrawal, at: row.decidedAt) }
            if let closed = row.closedAt { settle(row.withdrawal, at: closed) }
            paid[row.withdrawal, default: 0] += (row.payments ?? []).filter { $0.date <= now }.reduce(Int64(0)) { $0 + $1.amount }
        }
        func cycleStart(of item: ReservePaybackOffer) -> Date {
            switch item.withdrawal {
            case .cover(let id):
                if let cover = ledger.cycleCovers.first(where: { $0.id == id }) { return cover.cycleStart }
            case .transfer(let id):
                if let transfer = ledger.savingsTransfers.first(where: { $0.id == id }) { return transfer.cycleStart }
            case .purchase, .cycleShortfall: break
            }
            if let closed = ledger.savingHistory.first(where: {
                $0.cycleStart <= item.date && item.date < Dates.addDays(1, to: $0.cycleEnd)
            }) { return closed.cycleStart }
            return Finance.cycle(in: ledger, now: item.date).start
        }
        let order = items.indices.sorted {
            items[$0].date == items[$1].date ? items[$0].withdrawal.key < items[$1].withdrawal.key : items[$0].date < items[$1].date
        }
        var result = items
        for index in order {
            let item = items[index]
            var capacity = max(0, item.amount - paid[item.withdrawal, default: 0])
            guard capacity > 0 else { continue }
            let start = cycleStart(of: item).addingTimeInterval(-36 * 3600)
            let openUntil = settledAt[item.withdrawal] ?? .distantFuture
            for d in deposits.indices where capacity > 0 && deposits[d].left > 0 && deposits[d].date < openUntil &&
                (deposits[d].cycleStart >= start || deposits[d].date >= item.date) {
                let used = min(deposits[d].left, capacity)
                deposits[d].left -= used
                capacity -= used
                result[index].amount -= used
            }
        }
        return result.filter { $0.amount > 0 }
    }
    public static func paybackOffers(_ ledger: Ledger, now: Date) -> [ReservePaybackOffer] {
        let answered = Set((ledger.reservePaybacks ?? []).map(\.withdrawal) + ledger.savingsTopupDecisions.flatMap(\.withdrawals))
        return withdrawals(ledger, now: now).filter { !answered.contains($0.withdrawal) }
    }
    /// Positive N accepts; nil declines. Raises this cycle's target immediately.
    public static func answerPayback(_ withdrawal: ReserveWithdrawal, cycles: Int?, in ledger: inout Ledger, now: Date) throws {
        guard cycles.map({ (1...120).contains($0) }) ?? true,
              let offer = paybackOffers(ledger, now: now).first(where: { $0.withdrawal == withdrawal }) else {
            throw YubaiError.invalid("攒钱的金额或周期无效。")
        }
        var next = ledger
        var rows = next.reservePaybacks ?? []
        rows.append(ReservePayback(id: UUID(), withdrawal: withdrawal, amount: offer.amount, decidedAt: now,
                                  start: Finance.cycle(in: ledger, now: now).start, cycles: cycles))
        next.reservePaybacks = rows; next.updatedAt = max(next.updatedAt, now)
        // The combined target must remain valid even with several active paybacks.
        guard Finance.funds(next, now: now).savingRuleTarget <= Money.limit else { throw YubaiError.invalid("攒钱的金额或周期无效。") }
        try next.validate(); ledger = next
    }
    public static func paybackProgress(_ ledger: Ledger, now: Date) -> [ReservePaybackProgress] {
        let start = Finance.cycle(in: ledger, now: now).start
        let sources = Dictionary(uniqueKeysWithValues: withdrawals(ledger, now: now).map { ($0.withdrawal, $0.amount) })
        return (ledger.reservePaybacks ?? []).filter { $0.isActive(at: now) }.map { row in
            let total = min(row.amount, sources[row.withdrawal] ?? 0)
            let paid = min(total, (row.payments ?? []).filter { $0.date <= now }.reduce(0) { $0 + $1.amount })
            return ReservePaybackProgress(id: row.id, withdrawal: row.withdrawal, amount: total, paid: paid,
                remaining: total - paid, thisCycle: paybackDue(row, sourceAmount: total, cycleStart: start, now: now), completed: paid >= total)
        }
    }
    static func paybackDue(_ row: ReservePayback, sourceAmount: Int64, cycleStart: Date, now: Date) -> Int64 {
        guard let cycles = row.cycles, cycles > 0, row.isActive(at: now), row.start <= cycleStart else { return 0 }
        let payments = (row.payments ?? []).filter { $0.date <= now }
        if let payment = payments.first(where: { abs($0.cycleStart.timeIntervalSince(cycleStart)) < 36 * 3600 }) { return payment.amount }
        let paid = payments.filter { $0.cycleStart < cycleStart }.reduce(Int64(0)) { $0 + $1.amount }
        return min(max(0, min(row.amount, sourceAmount) - paid), (row.amount + Int64(cycles) - 1) / Int64(cycles))
    }
    static func paybackAmounts(_ ledger: Ledger, cycleStart: Date, now: Date) -> [(id: UUID, amount: Int64)] {
        guard let rows = ledger.reservePaybacks, !rows.isEmpty else { return [] }
        let sources = Dictionary(uniqueKeysWithValues: withdrawals(ledger, now: now).map { ($0.withdrawal, $0.amount) })
        return rows.map { ($0.id, paybackDue($0, sourceAmount: sources[$0.withdrawal] ?? 0, cycleStart: cycleStart, now: now)) }.filter { $0.amount > 0 }
    }
    static func recordPaybacks(_ ledger: inout Ledger, cycleStart: Date, saved: Int64, baseTarget: Int64, close: Date) {
        let amounts = paybackAmounts(ledger, cycleStart: cycleStart, now: close)
        var remaining = max(0, saved - baseTarget)
        guard var rows = ledger.reservePaybacks else { return }
        for item in amounts {
            guard let index = rows.firstIndex(where: { $0.id == item.id }) else { continue }
            let amount = min(remaining, item.amount)
            if amount > 0 {
                rows[index].payments = (rows[index].payments ?? []) + [ReservePaybackPayment(cycleStart: cycleStart, date: close, amount: amount)]
                remaining -= amount
            }
        }
        ledger.reservePaybacks = rows
    }
    /// Closes make-ups whose cycles end with this close and returns what is still unsaved;
    /// `closeCycles` puts it into the closing cycle's shortfall for the next payday question.
    static func expirePaybacks(_ ledger: inout Ledger, cycleStart: Date, close: Date) -> Int64 {
        guard var rows = ledger.reservePaybacks, !rows.isEmpty else { return 0 }
        let sources = Dictionary(uniqueKeysWithValues: withdrawals(ledger, now: close).map { ($0.withdrawal, $0.amount) })
        var expired: Int64 = 0
        for index in rows.indices {
            let row = rows[index]
            guard let cycles = row.cycles, row.isActive(at: close),
                  row.start <= cycleStart.addingTimeInterval(36 * 3600) else { continue }
            let earlier = ledger.savingHistory.filter {
                $0.cycleStart >= row.start.addingTimeInterval(-36 * 3600) && $0.cycleStart < cycleStart.addingTimeInterval(-36 * 3600)
            }.count
            guard earlier + 1 >= cycles else { continue }
            let total = min(row.amount, sources[row.withdrawal] ?? 0)
            let paid = (row.payments ?? []).filter { $0.date <= close }.reduce(Int64(0)) { $0 + $1.amount }
            guard total > paid else { continue }
            expired += total - paid
            rows[index].closedAt = close
        }
        ledger.reservePaybacks = rows
        return min(Money.limit, expired)
    }
    /// 认亏: stop asking for these make-ups from now on. What was already saved stays in 存着.
    public static func forgivePaybacks(_ ids: Set<UUID>, in ledger: inout Ledger, now: Date) throws {
        var next = ledger
        var rows = next.reservePaybacks ?? []
        var changed = false
        for index in rows.indices where ids.contains(rows[index].id) && rows[index].isActive(at: now) {
            rows[index].closedAt = now
            changed = true
        }
        guard changed else { throw YubaiError.invalid("这次存取记录已经变了。") }
        next.reservePaybacks = rows
        next.updatedAt = max(next.updatedAt, now)
        try next.validate(); ledger = next
    }
    static func validatePaybacks(in ledger: Ledger) throws {
        let rows = ledger.reservePaybacks ?? []
        func valid(_ date: Date) -> Bool { (-2_208_988_800...7_258_118_400).contains(date.timeIntervalSince1970) }
        guard rows.count <= 5000, Set(rows.map(\.id)).count == rows.count, Set(rows.map(\.withdrawal)).count == rows.count,
              rows.allSatisfy({ row in
                  let payments = row.payments ?? []
                  return (1...Money.limit).contains(row.amount) && valid(row.start) && valid(row.decidedAt) &&
                      (row.closedAt.map(valid) ?? true) &&
                      (row.cycles.map { (1...120).contains($0) } ?? payments.isEmpty) &&
                      Set(payments.map(\.cycleStart)).count == payments.count && payments.count <= 5000 &&
                      payments.allSatisfy { valid($0.cycleStart) && valid($0.date) && $0.cycleStart >= row.start && (1...row.amount).contains($0.amount) } &&
                      payments.reduce(Int64(0)) { $0 + $1.amount } <= row.amount
              }) else { throw YubaiError.invalid("攒钱的金额或周期无效。") }
    }
}
