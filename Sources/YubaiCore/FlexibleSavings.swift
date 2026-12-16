import Foundation

/// A change of earmarking, never a bank transaction or an expense.
public struct SavingsTransfer: Codable, Equatable, Identifiable, Sendable {
    public enum Direction: String, Codable, Sendable { case take, putBack }
    public enum PutBackAllocation: String, Codable, Sendable {
        /// Counts toward the current cycle's remaining saving plan first; any excess is extra savings.
        case cyclePlan
        /// Additional savings on top of the current cycle's remaining saving plan.
        case extra
    }
    public var id: UUID
    public var date: Date
    public var cycleStart: Date
    public var direction: Direction
    public var amount: Int64
    /// Legacy withdrawals could release part of the cycle's saving target.
    /// That portion is already accounted for by the reduced target.
    public var fromSetAside: Int64
    /// Optional for backward compatibility; nil means `.extra` (does not offset the cycle plan).
    public var allocation: PutBackAllocation?
    public var effectiveAllocation: PutBackAllocation { allocation ?? .extra }
    /// YHU-8:「存着」与「本月先攒」周期内彻底独立，手动「存进去」不再抵扣本月先攒。
    /// Only put-backs stored as `.cyclePlan` by the earlier model still offset their own cycle's plan (YHU-33).
    public var countsTowardPlan: Bool { direction == .putBack && allocation == .cyclePlan }
    public var delta: Int64 { direction == .putBack ? amount : -(amount - fromSetAside) }

    public init(id: UUID, date: Date, cycleStart: Date, direction: Direction, amount: Int64, fromSetAside: Int64, allocation: PutBackAllocation? = nil) {
        self.id = id; self.date = date; self.cycleStart = cycleStart; self.direction = direction
        self.amount = amount; self.fromSetAside = fromSetAside; self.allocation = allocation
    }
}

public enum SavingsTopupChoice: String, Codable, Equatable, Sendable {
    /// 本期补齐 (payday view): add the shortfall/withdrawal onto the current/next cycle's saving plan until satisfied.
    case makeUpNextCycle
    /// 上期认亏: waive the shortfall/withdrawal permanently and continue with the normal rule.
    case forgive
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
    public var shortfallAmount: Int64 = 0
    public var withdrawalAmount: Int64 = 0
    public var id: String { "savingsTopup:" + withdrawals.map(\.key).sorted().joined(separator: ":") }
}

extension ReserveWithdrawal {
    var key: String {
        switch self {
        case .purchase(let id): "purchase:" + id.uuidString
        case .cover(let id): "cover:" + id.uuidString
        case .transfer(let id): "transfer:" + id.uuidString
        case .cycleShortfall(let start): "shortfall:" + String(start.timeIntervalSince1970)
        }
    }
    var isCycleShortfall: Bool {
        if case .cycleShortfall = self { return true }
        return false
    }
}

extension Reserve {
    public struct TransferPreview: Equatable, Sendable {
        public var savedBefore: Int64
        public var savedAfter: Int64
        public var availableBefore: Int64
        public var availableAfter: Int64
        public var valid: Bool
        public var remainingSavingBefore: Int64 = 0
        public var remainingSavingAfter: Int64 = 0
    }

    /// YHU-8:「存进去」只从还能花额外存入「存着」，不再抵扣「本月先攒」，无需二选一。
    public static func needsPutBackAllocationChoice(_ ledger: Ledger, now: Date) -> Bool {
        false
    }

    public static func transferPreview(_ ledger: Ledger, direction: SavingsTransfer.Direction, amount: Int64,
                                       allocation: SavingsTransfer.PutBackAllocation = .extra, now: Date) -> TransferPreview {
        let funds = Finance.funds(ledger, now: now)
        let saved = funds.fixedSavingsTotal
        let remaining = funds.spendable.remainingSaving
        guard let row = proposedTransfer(direction, amount: amount, allocation: allocation, funds: funds, now: now) else {
            return TransferPreview(savedBefore: saved, savedAfter: saved, availableBefore: funds.available,
                                   availableAfter: funds.available, valid: false,
                                   remainingSavingBefore: remaining, remainingSavingAfter: remaining)
        }
        var projected = ledger
        projected.savingsTransfers.append(row)
        let after = Finance.funds(projected, now: now)
        return TransferPreview(savedBefore: saved, savedAfter: after.fixedSavingsTotal,
                               availableBefore: funds.available, availableAfter: after.available, valid: true,
                               remainingSavingBefore: remaining, remainingSavingAfter: after.spendable.remainingSaving)
    }

    private static func proposedTransfer(_ direction: SavingsTransfer.Direction, amount: Int64,
                                         allocation: SavingsTransfer.PutBackAllocation, funds: Funds, now: Date) -> SavingsTransfer? {
        guard (1...Money.limit).contains(amount) else { return nil }
        let storedAllocation: SavingsTransfer.PutBackAllocation?
        switch direction {
        case .take:
            guard amount <= funds.fixedSavingsTotal else { return nil }
            storedAllocation = nil
        case .putBack:
            guard amount <= funds.available else { return nil }
            guard funds.fixedSavingsTotal <= Money.limit - amount,
                  funds.fixedSavingsTotal + funds.savingTarget <= Money.limit - amount else { return nil }
            storedAllocation = nil
        }
        return SavingsTransfer(id: UUID(), date: now, cycleStart: funds.cycleStart, direction: direction,
                               amount: amount, fromSetAside: 0, allocation: storedAllocation)
    }

    @discardableResult public static func transfer(_ direction: SavingsTransfer.Direction, amount: Int64,
                                                   allocation: SavingsTransfer.PutBackAllocation = .extra,
                                                   in ledger: inout Ledger, now: Date) throws -> SavingsTransfer {
        let funds = Finance.funds(ledger, now: now)
        guard let row = proposedTransfer(direction, amount: amount, allocation: allocation, funds: funds, now: now) else {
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
        guard let row = ledger.savingsTransfers.first(where: { $0.id == id }) else { throw YubaiError.invalid("找不到这笔存取记录。") }
        var next = ledger
        next.savingsTransfers.removeAll { $0.id == id }
        next.savingsTopupDecisions.removeAll { $0.transferID == id }
        for index in next.savingHistory.indices where next.savingHistory[index].leftoverTransferID == id {
            next.savingHistory[index].leftover = 0
            next.savingHistory[index].leftoverTransferID = nil
            next.savingHistory[index].leftoverChoice = .keep
        }
        if row.direction == .putBack {
            try checkReserveRemoval(postedOn: row.date, from: ledger, to: next, now: now)
        }
        next.updatedAt = max(next.updatedAt, now)
        try next.validate(); ledger = next
    }

    static let removalBreaksTimeline = "后面的存取用到了这笔钱，请用「拿来花」调整。"

    /// YHU-33: removing or lowering an earlier deposit into 存着 must not leave a later withdrawal or
    /// purchase without money, nor rewrite a cycle that already settled against 存着 at its close.
    static func checkReserveRemoval(postedOn date: Date, from ledger: Ledger, to projected: Ledger, now: Date) throws {
        let settledLater = ledger.savingHistory.contains {
            let closedAt = Dates.addDays(1, to: $0.cycleEnd)
            return ($0.reserveTruncated ?? 0) > 0 && date < closedAt && closedAt <= now
        }
        let before = ledger.fixedSavingsActivity(now: .distantFuture)
        let after = projected.fixedSavingsActivity(now: .distantFuture)
        if (settledLater && after.total < before.total) || after.shortage > before.shortage {
            throw YubaiError.invalid(removalBreaksTimeline)
        }
    }

    /// An unanswered question stays in the shared queue. A recorded answer,
    /// including zero or forgiving, consumes every included item permanently.
    /// Aggregates both unfunded closed-cycle shortfalls and prior-cycle reserve withdrawals.
    public static func topupOffer(_ ledger: Ledger, now: Date) -> SavingsTopupOffer? {
        // While the salary is late the old cycle has not closed; a make-up now would come out of its leftover.
        guard Finance.cycleInfo(in: ledger, now: now).lateSince == nil else { return nil }
        let answered = Set(ledger.savingsTopupDecisions.flatMap(\.withdrawals) + (ledger.reservePaybacks ?? []).map(\.withdrawal))
        let pending = withdrawals(ledger, now: now).filter { !answered.contains($0.withdrawal) }
        guard !pending.isEmpty else { return nil }
        let today = Dates.day(now)
        let plan = Finance.anchorPlan(in: ledger, now: now)
        let receipts: [Entry] = plan.map { plan in
            ledger.activeEntries.filter { $0.nature == .income && $0.planID == plan.id && $0.occurrence != nil }
        } ?? []
        let schedule = plan.map { plan in
            plan.schedule(through: Dates.addDays(366, to: now)).filter { !plan.isSkipped(on: $0.date) }
        } ?? []
        var eligible: [(ReservePaybackOffer, Date)] = []
        for item in pending {
            if item.withdrawal.isCycleShortfall {
                let trigger = Dates.day(item.date)
                if trigger <= today { eligible.append((item, trigger)) }
                continue
            }
            guard plan != nil else { continue }
            let first = schedule.compactMap { occ -> Date? in
                let received = receipts.filter { Dates.day($0.occurrence!) == Dates.day(occ.date) }.map(\.date).min()
                let date = received.map(Dates.day) ?? Dates.day(occ.date)
                return date > Dates.day(item.date) ? date : nil
            }.min()
            if let first, first <= today { eligible.append((item, first)) }
        }
        guard !eligible.isEmpty else { return nil }
        let shortfallAmount = eligible.filter { $0.0.withdrawal.isCycleShortfall }.reduce(Int64(0)) { $0 + $1.0.amount }
        let withdrawalAmount = eligible.filter { !$0.0.withdrawal.isCycleShortfall }.reduce(Int64(0)) { $0 + $1.0.amount }
        return SavingsTopupOffer(withdrawals: eligible.map { $0.0.withdrawal }.sorted { $0.key < $1.key },
                                 amount: shortfallAmount + withdrawalAmount,
                                 payday: eligible.map(\.1).min()!,
                                 shortfallAmount: shortfallAmount,
                                 withdrawalAmount: withdrawalAmount)
    }

    /// 做法 B payday confirmation: either add the shortfall/withdrawals onto the current cycle's
    /// saving plan (`makeUpNextCycle`) or waive them permanently (`forgive`).
    public static func resolveTopup(_ offer: SavingsTopupOffer, choice: SavingsTopupChoice, in ledger: inout Ledger, now: Date) throws {
        guard topupOffer(ledger, now: now) == offer else { throw YubaiError.invalid("这次存取记录已经变了。") }
        var next = ledger
        switch choice {
        case .forgive:
            next.savingsTopupDecisions.append(SavingsTopupDecision(id: UUID(), withdrawals: offer.withdrawals,
                                                                   date: now, amount: 0, transferID: nil))
        case .makeUpNextCycle:
            let byWithdrawal = Dictionary(uniqueKeysWithValues: withdrawals(ledger, now: now).map { ($0.withdrawal, $0.amount) })
            let cycleStart = Finance.cycle(in: ledger, now: now).start
            var rows = next.reservePaybacks ?? []
            for withdrawal in offer.withdrawals {
                guard let amount = byWithdrawal[withdrawal], amount > 0 else {
                    throw YubaiError.invalid("这次存取记录已经变了。")
                }
                rows.append(ReservePayback(id: UUID(), withdrawal: withdrawal, amount: amount,
                                           decidedAt: now, start: cycleStart, cycles: 1))
            }
            next.reservePaybacks = rows
            guard Finance.funds(next, now: now).savingRuleTarget <= Money.limit else {
                throw YubaiError.invalid("攒钱的金额或周期无效。")
            }
        }
        next.updatedAt = max(next.updatedAt, now)
        try next.validate(); ledger = next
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
                  ($0.direction == .putBack || $0.allocation == nil) }),
              answers.count <= 100_000, Set(answers.map(\.id)).count == answers.count,
              Set(answered).count == answered.count,
              answers.allSatisfy({ answer in dateValid(answer.date) && !answer.withdrawals.isEmpty && answer.withdrawals.count <= 100_000 &&
                  (0...Money.limit).contains(answer.amount) && (answer.amount == 0 ? answer.transferID == nil : transfers.contains(where: { row in row.id == answer.transferID && row.direction == .putBack && row.amount == answer.amount })) })
        else { throw YubaiError.invalid("存取记录无效。") }
    }
}
