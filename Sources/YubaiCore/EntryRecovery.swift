import Foundation

public struct RecoveryParticipant: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var amount: Int64

    public init(id: UUID = UUID(), name: String, amount: Int64) {
        self.id = id
        self.name = name
        self.amount = amount
    }
}

public struct EntryRecovery: Equatable, Sendable {
    public struct Person: Equatable, Identifiable, Sendable {
        public var id: UUID { participant.id }
        public let participant: RecoveryParticipant
        /// This person's latest receipt; a share may come back in several.
        public let receipt: Entry?
        /// Everything this person has paid back so far.
        public var received: Int64 = 0
        /// What this person still owes.
        public var outstanding: Int64 { max(0, participant.amount - received) }
        public var isPending: Bool { outstanding > 0 }
    }

    public let kind: PendingRecovery
    public let remaining: Int64
    public let people: [Person]
    public let receipts: [Entry]
    public var isSettled: Bool { remaining == 0 }

    public static func pendingAmount(for entry: Entry) -> Int64 {
        switch entry.pendingRecovery {
        case .reimbursement: entry.amount
        case .split: entry.personalExpense.map { entry.amount - $0 }
            ?? entry.recoveryParticipants?.reduce(0) { $0 + $1.amount } ?? 0
        case nil: 0
        }
    }

    public static func status(for original: Entry, in ledger: Ledger, now: Date) -> Self? {
        guard original.deletedAt == nil, original.pendingRecovery != nil else { return nil }
        let receipts = ledger.entries.filter {
            $0.deletedAt == nil && $0.nature == .refund && $0.relatedEntryID == original.id && $0.date <= now
        }
        return status(for: original, receipts: receipts)
    }

    static func receiptsByBill(in ledger: Ledger, now: Date) -> [UUID: [Entry]] {
        var receipts: [UUID: [Entry]] = [:]
        for entry in ledger.entries where entry.deletedAt == nil && entry.nature == .refund && entry.date <= now {
            if let id = entry.relatedEntryID { receipts[id, default: []].append(entry) }
        }
        return receipts
    }

    static func status(for original: Entry, receipts: [Entry]) -> Self? {
        guard original.deletedAt == nil, let kind = original.pendingRecovery else { return nil }
        let people = (original.recoveryParticipants ?? []).map { participant in
            let own = receipts.filter { $0.recoveryParticipantID == participant.id }
            return Person(participant: participant, receipt: own.max { ($0.recordedAt ?? $0.date) < ($1.recordedAt ?? $1.date) },
                          received: own.reduce(0) { $0 + $1.amount })
        }
        return Self(kind: kind, remaining: max(0, pendingAmount(for: original) - receipts.reduce(0) { $0 + $1.amount }),
                    people: people, receipts: receipts)
    }

    public static func defaultAccount(for original: Entry, in ledger: Ledger, now: Date = Dates.now) -> Account? {
        let active = ledger.accounts.filter { !$0.archived }
        let liquid = active.filter { $0.kind == .bank || $0.kind == .cash }
        if let paidFrom = liquid.first(where: { $0.id == original.accountID }) { return paidFrom }
        let plans = ledger.plans.filter {
            $0.active && $0.stoppedAt.map { $0 > now } != false &&
                $0.endDate.map { Dates.day($0) >= Dates.day(now) } != false &&
                $0.inflow && $0.nature == .income && $0.frequency != .once
        }
        for plan in plans.filter(Payday.isSalaryPlan) + plans.filter({ !Payday.isSalaryPlan($0) }) {
            if let account = liquid.first(where: { $0.id == plan.accountID }) { return account }
        }
        return liquid.first { $0.kind == .bank } ?? liquid.first { $0.kind == .cash }
    }

    static func redistribute(_ people: [RecoveryParticipant], originalID: UUID, pending: Int64, in ledger: Ledger) throws -> [RecoveryParticipant]? {
        let receipts = ledger.activeEntries.filter { $0.nature == .refund && $0.relatedEntryID == originalID }
        let received = receipts.reduce(Int64(0)) { $0 + $1.amount }
        guard pending >= received else { throw YubaiError.invalid("待收金额不能少于已收回的金额。") }
        let paid = receipts.reduce(into: [UUID: Int64]()) { sums, receipt in
            if let person = receipt.recoveryParticipantID { sums[person, default: 0] += receipt.amount }
        }
        let remaining = pending - received
        // Anyone not yet paid in full shares what is left, on top of whatever part they already paid.
        let unpaid = people.filter { paid[$0.id, default: 0] < $0.amount }
        let recipients = unpaid.isEmpty && remaining > 0 ? [RecoveryParticipant(name: "TA", amount: remaining)] : unpaid
        let count = Int64(recipients.count)
        let share = count > 0 ? remaining / count : 0
        let extra = count > 0 ? remaining % count : 0
        let allocations = Dictionary(uniqueKeysWithValues: recipients.enumerated().map {
            ($0.element.id, paid[$0.element.id, default: 0] + share + ($0.offset == 0 ? extra : 0))
        })
        let known = Set(people.map(\.id))
        let updated = (people + recipients.filter { !known.contains($0.id) }).compactMap { person -> RecoveryParticipant? in
            let amount = allocations[person.id] ?? paid[person.id] ?? 0
            guard amount > 0 else { return nil }
            return RecoveryParticipant(id: person.id, name: person.name, amount: amount)
        }
        return updated.isEmpty ? nil : updated
    }

    @discardableResult public static func receive(originalID: UUID, participantID: UUID? = nil, into accountID: UUID,
                                                  in ledger: inout Ledger, now: Date) throws -> Entry {
        guard let original = ledger.entries.first(where: { $0.id == originalID && $0.date <= now }),
              let status = status(for: original, in: ledger, now: now), status.remaining > 0 else {
            throw YubaiError.invalid("这笔钱已收回，或原账单已删除。")
        }
        guard ledger.accounts.contains(where: { $0.id == accountID }) else {
            throw YubaiError.invalid("收款账户已删除。")
        }
        let amount: Int64
        if let participantID {
            guard let person = status.people.first(where: { $0.id == participantID }), person.isPending else {
                throw YubaiError.invalid("这笔分摊已收回。")
            }
            amount = min(person.outstanding, status.remaining)
        } else {
            guard status.people.isEmpty else { throw YubaiError.invalid("请选择收到的分摊。") }
            amount = status.remaining
        }

        var receipt = Entry(date: now, amount: amount, nature: .refund, accountID: accountID,
                            title: original.displayTitle, category: original.category)
        receipt.recordedAt = now
        receipt.relatedEntryID = original.id
        receipt.recoveryParticipantID = participantID
        // Keep the explicit marker so older receipts can still follow their stored routing.
        receipt.recoveryIntoReserve = false
        // Reports already show the original's personal share. The cash entry
        // still credits the receiving account and reverses the full hold.
        if status.kind == .split, original.personalExpense != nil { receipt.personalExpense = 0 }
        receipt.subcategory = original.subcategory
        var next = ledger
        next.entries.append(receipt)
        try next.validate()
        ledger = next
        return receipt
    }

    /// Deletes the bill and every refund or reimbursement receipt still linked to it, whether or not
    /// it is still marked 待报销 / 待 AA. Returns every entry this one deletion touched, so its undo
    /// brings back exactly those.
    @discardableResult public static func delete(_ id: UUID, from ledger: inout Ledger, now: Date) throws -> Set<UUID> {
        guard let index = ledger.entries.firstIndex(where: { $0.id == id && $0.deletedAt == nil }) else {
            throw YubaiError.invalid("账单已删除。")
        }
        var next = ledger
        let original = next.entries[index]
        var deleted: Set<UUID> = [id]
        next.entries[index].deletedAt = now
        Reconciliation.syncAnchor(with: original, restoring: false, in: &next)
        if original.nature == .expense {
            for index in next.entries.indices where next.entries[index].relatedEntryID == id
                && next.entries[index].nature == .refund && next.entries[index].deletedAt == nil {
                next.entries[index].deletedAt = now
                deleted.insert(next.entries[index].id)
            }
        }
        // Replay both versions: a deposit already spent by a later withdrawal leaves the total unchanged.
        try Reserve.checkReserveRemoval(postedOn: original.date, from: ledger, to: next, now: now)
        try next.validate()
        ledger = next
        return deleted
    }

    /// Undoes one `delete`: only the entries it deleted at that moment come back,
    /// so edits made since (categories, other bills) stay as they are.
    public static func undoDelete(_ ids: Set<UUID>, deletedAt: Date, in ledger: inout Ledger) throws {
        var next = ledger
        var restored = false
        // Storage rounds dates, so match the deletion moment to the second.
        for index in next.entries.indices where ids.contains(next.entries[index].id)
            && next.entries[index].deletedAt.map({ abs($0.timeIntervalSince(deletedAt)) < 1 }) == true {
            next.entries[index].deletedAt = nil
            Reconciliation.syncAnchor(with: next.entries[index], restoring: true, in: &next)
            restored = true
        }
        guard restored else { throw YubaiError.invalid("这笔账单已不在最近删除里。") }
        try FixedFlows.checkRestorable(ids, in: ledger)
        try next.validate()
        ledger = next
    }

    static func goesToReserve(_ receipt: Entry) -> Bool {
        receipt.recoveryIntoReserve == true
    }

    static func reserveReceipts(in ledger: Ledger, now: Date) -> [Entry] {
        let candidates = ledger.entries.filter {
            $0.deletedAt == nil && $0.nature == .refund && $0.date <= now && goesToReserve($0)
        }
        guard !candidates.isEmpty else { return [] }
        let originals = Set(ledger.entries.lazy.filter { $0.deletedAt == nil && !$0.fromReserve && $0.nature == .expense }.map(\.id))
        return candidates.filter { $0.relatedEntryID.map { originals.contains($0) } == true }
    }

    static func spendableAmount(_ entry: Entry, original: Entry, in ledger: Ledger) -> Int64 {
        if original.pendingRecovery != nil {
            return entry.nature == .expense ? entry.amount : -entry.amount
        }
        return Finance.spendingAmount(entry, ledger: ledger)
    }
}
