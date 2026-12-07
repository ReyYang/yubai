import Foundation

/// A change of earmarking, never a bank transaction or an expense.
public struct SavingsTransfer: Codable, Equatable, Identifiable, Sendable {
    public enum Direction: String, Codable, Sendable { case take, putBack }
    public var id: UUID
    public var date: Date
    public var cycleStart: Date
    public var direction: Direction
    public var amount: Int64
    /// Legacy withdrawals could release part of the cycle's saving target.
    /// That portion is already accounted for by the reduced target.
    public var fromSetAside: Int64
    /// 存进去 · 计入本月计划: fills this cycle's 本月要存 first; any excess is an extra deposit.
    /// nil or false: 额外存入, the whole amount comes out of 还能花.
    public var towardPlan: Bool?
    public var countsTowardPlan: Bool { direction == .putBack && towardPlan == true }
    public var delta: Int64 { direction == .putBack ? amount : -(amount - fromSetAside) }
}

public struct SavingsTopupDecision: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var withdrawals: [ReserveWithdrawal]
    public var date: Date
    public var amount: Int64
    public var transferID: UUID?
}

public struct SavingsTopupOffer: Equatable, Identifiable, Sendable {
    public var withdrawals: [ReserveWithdrawal]
    public var amount: Int64
    public var payday: Date
    public var id: String { "savingsTopup:" + withdrawals.map(\.key).sorted().joined(separator: ":") }
}

extension ReserveWithdrawal {
    var key: String {
        switch self {
        case .purchase(let id): "purchase:" + id.uuidString
        case .cover(let id): "cover:" + id.uuidString
        case .transfer(let id): "transfer:" + id.uuidString
        }
    }
}

extension Reserve {
    public struct TransferPreview: Equatable, Sendable {
        public var savedBefore: Int64
        public var savedAfter: Int64
        public var availableBefore: Int64
        public var availableAfter: Int64
        public var valid: Bool
    }

    /// 存进去 asks 计入本月计划 or 额外存入 only while this cycle still has 本月剩余要存.
    public static func asksPlanChoice(_ ledger: Ledger, now: Date) -> Bool {
        Finance.funds(ledger, now: now).spendable.remainingSaving > 0
    }

    public static func transferPreview(_ ledger: Ledger, direction: SavingsTransfer.Direction, amount: Int64, towardPlan: Bool = false, now: Date) -> TransferPreview {
        let funds = Finance.funds(ledger, now: now)
        let saved = funds.fixedSavingsTotal
        guard let row = proposedTransfer(direction, amount: amount, towardPlan: towardPlan, funds: funds, now: now) else {
            return TransferPreview(savedBefore: saved, savedAfter: saved, availableBefore: funds.available, availableAfter: funds.available, valid: false)
        }
        var projected = ledger
        projected.savingsTransfers.append(row)
        let after = Finance.funds(projected, now: now)
        return TransferPreview(savedBefore: saved, savedAfter: after.fixedSavingsTotal,
                               availableBefore: funds.available, availableAfter: after.available, valid: true)
    }

    private static func proposedTransfer(_ direction: SavingsTransfer.Direction, amount: Int64, towardPlan: Bool, funds: Funds, now: Date) -> SavingsTransfer? {
        guard (1...Money.limit).contains(amount) else { return nil }
        // With nothing left to fill this cycle, 存进去 is always 额外存入.
        let planned = direction == .putBack && towardPlan && funds.spendable.remainingSaving > 0
        switch direction {
        case .take:
            guard amount <= funds.fixedSavingsTotal else { return nil }
        case .putBack:
            // Only the part beyond 本月剩余要存 comes out of 还能花.
            let fromSpendable = planned ? amount - min(amount, funds.spendable.remainingSaving) : amount
            guard fromSpendable <= funds.available, funds.fixedSavingsTotal + funds.savingTarget <= Money.limit - amount else { return nil }
        }
        return SavingsTransfer(id: UUID(), date: now, cycleStart: funds.cycleStart, direction: direction, amount: amount, fromSetAside: 0,
                               towardPlan: planned ? true : nil)
    }

    @discardableResult public static func transfer(_ direction: SavingsTransfer.Direction, amount: Int64, towardPlan: Bool = false, in ledger: inout Ledger, now: Date) throws -> SavingsTransfer {
        let funds = Finance.funds(ledger, now: now)
        guard let row = proposedTransfer(direction, amount: amount, towardPlan: towardPlan, funds: funds, now: now) else {
            throw YubaiError.invalid(direction == .take ? "存着的钱不够。" : "还能花的金额不够。")
        }
        var next = ledger
        next.savingsTransfers.append(row)
        next.updatedAt = max(next.updatedAt, now)
        try next.validate(); ledger = next
        return row
    }

    /// The App uses its shared whole-ledger undo snapshot; this operation also
    /// supports reversing a transfer by identity without altering cash postings.
    public static func undoTransfer(_ id: UUID, in ledger: inout Ledger, now: Date) throws {
        guard ledger.savingsTransfers.contains(where: { $0.id == id }) else { throw YubaiError.invalid("找不到这笔存取记录。") }
        var next = ledger
        next.savingsTransfers.removeAll { $0.id == id }
        next.savingsTopupDecisions.removeAll { $0.transferID == id }
        next.updatedAt = max(next.updatedAt, now)
        try next.validate(); ledger = next
    }

    /// An unanswered question stays in the shared queue. A recorded answer,
    /// including zero, consumes every included withdrawal permanently.
    public static func topupOffer(_ ledger: Ledger, now: Date) -> SavingsTopupOffer? {
        guard let plan = Finance.anchorPlan(in: ledger, now: now) else { return nil }
        let answered = Set(ledger.savingsTopupDecisions.flatMap(\.withdrawals) + (ledger.reservePaybacks ?? []).map(\.withdrawal))
        let receipts = ledger.activeEntries.filter { $0.nature == .income && $0.planID == plan.id && $0.occurrence != nil }
        let pending = withdrawals(ledger, now: now).filter { !answered.contains($0.withdrawal) }
        guard !pending.isEmpty else { return nil }
        let schedule = plan.schedule(through: Dates.addDays(366, to: now)).filter { !plan.isSkipped(on: $0.date) }
        var eligible: [(ReservePaybackOffer, Date)] = []
        for withdrawal in pending {
            let first = schedule.compactMap { item -> Date? in
                let received = receipts.filter { Dates.day($0.occurrence!) == Dates.day(item.date) }.map(\.date).min()
                let date = received.map(Dates.day) ?? Dates.day(item.date)
                return date > Dates.day(withdrawal.date) ? date : nil
            }.min()
            if let first, first <= Dates.day(now) { eligible.append((withdrawal, first)) }
        }
        guard !eligible.isEmpty else { return nil }
        return SavingsTopupOffer(withdrawals: eligible.map { $0.0.withdrawal }.sorted { $0.key < $1.key },
                                 amount: eligible.reduce(0) { $0 + $1.0.amount }, payday: eligible.map(\.1).min()!)
    }

    public static func answerTopup(_ offer: SavingsTopupOffer, amount: Int64, in ledger: inout Ledger, now: Date) throws {
        guard topupOffer(ledger, now: now) == offer, amount >= 0, amount <= offer.amount else { throw YubaiError.invalid("这次存取记录已经变了。") }
        var next = ledger
        let transferID = amount > 0 ? try transfer(.putBack, amount: amount, in: &next, now: now).id : nil
        next.savingsTopupDecisions.append(SavingsTopupDecision(id: UUID(), withdrawals: offer.withdrawals, date: now, amount: amount, transferID: transferID))
        next.updatedAt = max(next.updatedAt, now)
        try next.validate(); ledger = next
    }

    static func validateFlexibleSavings(in ledger: Ledger) throws {
        func dateValid(_ date: Date) -> Bool { (-2_208_988_800...7_258_118_400).contains(date.timeIntervalSince1970) }
        let transfers = ledger.savingsTransfers, answers = ledger.savingsTopupDecisions
        let answered = answers.flatMap(\.withdrawals)
        guard transfers.count <= 100_000, Set(transfers.map(\.id)).count == transfers.count,
              transfers.allSatisfy({ dateValid($0.date) && dateValid($0.cycleStart) && (1...Money.limit).contains($0.amount) &&
                  (0...$0.amount).contains($0.fromSetAside) && ($0.direction == .take || $0.fromSetAside == 0) &&
                  ($0.towardPlan != true || $0.direction == .putBack) }),
              answers.count <= 100_000, Set(answers.map(\.id)).count == answers.count,
              Set(answered).count == answered.count,
              answers.allSatisfy({ answer in dateValid(answer.date) && !answer.withdrawals.isEmpty && answer.withdrawals.count <= 100_000 &&
                  (0...Money.limit).contains(answer.amount) && (answer.amount == 0 ? answer.transferID == nil : transfers.contains(where: { row in row.id == answer.transferID && row.direction == .putBack && row.amount == answer.amount })) })
        else { throw YubaiError.invalid("存取记录无效。") }
    }
}
