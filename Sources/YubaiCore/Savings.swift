import Foundation

public enum SavingRule: Codable, Equatable, Sendable {
    case fixed(Int64)
    case share(Int)
    public var isValid: Bool {
        switch self { case .fixed(let amount): (0...Money.limit).contains(amount); case .share(let percent): (1...90).contains(percent) }
    }
    public func target(income: Int64) -> Int64 {
        switch self {
        case .fixed(let amount): return max(0, amount)
        case .share(let percent):
            var value = Decimal(max(0, income)) * Decimal(percent) / 100
            var rounded = Decimal(); NSDecimalRound(&rounded, &value, 0, .plain)
            return NSDecimalNumber(decimal: rounded).int64Value
        }
    }
}

extension Ledger {
    public mutating func switchSavingMode(sharing: Bool) {
        savingRule = sharing ? .share(lastSavingSharePercent ?? 20) : .fixed(lastFixedSavingTarget ?? 0)
    }

    /// Income earmarks, investment redemptions into savings, and legacy cash-deposit transfers count on the cash account's posting date.
    func fixedSavingsPosting(for entry: Entry, accountsByID: [UUID: Account], now: Date) -> (account: Account, date: Date)? {
        guard entry.deletedAt == nil else { return nil }
        let accountID: UUID?
        switch entry.nature {
        case .income:
            guard entry.intoFixedSavings else { return nil }
            accountID = entry.accountID
        case .investSell:
            guard entry.intoFixedSavings || entry.savingsSide == .savings else { return nil }
            accountID = entry.accountID
        case .transfer:
            let fromInvestment = accountsByID[entry.accountID]?.kind == .investment
            if fromInvestment {
                guard entry.intoFixedSavings || entry.savingsSide == .savings else { return nil }
            } else {
                guard entry.intoFixedSavings else { return nil }
            }
            accountID = entry.otherAccountID
        default: return nil
        }
        guard let accountID, let account = accountsByID[accountID],
              account.holdsCash else { return nil }
        let date = entry.postingDate(for: accountID)
        return date <= now ? (account, date) : nil
    }

    /// Cash-to-investment purchases funded explicitly from 存着 (`fromReserve == true` or `savingsSide == .savings`).
    func investmentBuyPosting(for entry: Entry, accountsByID: [UUID: Account], now: Date) -> (account: Account, date: Date)? {
        guard entry.deletedAt == nil, entry.fromReserve || entry.savingsSide == .savings,
              let account = accountsByID[entry.accountID], account.holdsCash else { return nil }
        if entry.nature == .investBuy {
            if let destination = entry.otherAccountID {
                guard accountsByID[destination]?.kind == .investment else { return nil }
            }
        } else if entry.nature == .transfer {
            guard let destination = entry.otherAccountID, accountsByID[destination]?.kind == .investment else { return nil }
        } else {
            return nil
        }
        let date = entry.postingDate(for: account.id)
        return date <= now ? (account, date) : nil
    }

    func needsReserveFundingCheck(_ entry: Entry) -> Bool {
        if entry.fromReserve { return true }
        guard entry.savingsSide == .savings else { return false }
        let accountsByID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        return investmentBuyPosting(for: entry, accountsByID: accountsByID, now: .distantFuture) != nil
    }

    /// Pre-YHU-7 cash-to-investment bills (`savingsSide == nil && !fromReserve`) that keep legacy replay
    /// so existing ledgers' historical 存着 balances do not jump on upgrade.
    private func legacyInvestmentBuyPosting(for entry: Entry, accountsByID: [UUID: Account]) -> (account: Account, date: Date)? {
        guard entry.deletedAt == nil, entry.savingsSide == nil, !entry.fromReserve,
              let account = accountsByID[entry.accountID], account.holdsCash else { return nil }
        if let destination = entry.otherAccountID {
            guard entry.nature == .investBuy || entry.nature == .transfer,
                  accountsByID[destination]?.kind == .investment else { return nil }
        } else {
            guard entry.nature == .investBuy else { return nil }
        }
        return (account, entry.postingDate(for: account.id))
    }

    struct PlanDeposit {
        let amount: Int64
        let date: Date
        let recordedAt: Date
        let isLegacyInvestment: Bool
        let affectsSavingsBalance: Bool
    }

    /// Open cycles never offset「本月先攒」(YHU-8: 存着与本月先攒彻底独立).
    /// When `includeClosedLegacyInvestments` is true (used only by `fixedSavingsActivity`),
    /// pre-YHU-7 closed historical cycles (`orthogonalModel != true`) retain their legacy replay
    /// so existing ledgers' historical「存着」balances never jump on upgrade.
    ///
    /// YHU-33: put-backs stored as `.cyclePlan` by the pre-YHU-8 model still offset the plan of the cycle they
    /// were made in, including a cycle that was open at upgrade and closes afterwards. New put-backs never
    /// carry `.cyclePlan`, so this only keeps old ledgers from being asked to save the same amount twice.
    func planDeposits(accountsByID: [UUID: Account], now: Date, includeClosedLegacyInvestments: Bool = false) -> [PlanDeposit] {
        let today = Dates.day(now)
        guard includeClosedLegacyInvestments else {
            return savingsTransfers.compactMap { transfer in
                guard transfer.direction == .putBack, transfer.allocation == .cyclePlan, transfer.date <= now,
                      closedSavingCycle(containing: transfer.date, by: today) == nil else { return nil }
                return PlanDeposit(amount: transfer.amount, date: transfer.date, recordedAt: transfer.date,
                                   isLegacyInvestment: false, affectsSavingsBalance: true)
            }
        }
        var result: [PlanDeposit] = []
        for transfer in savingsTransfers where transfer.direction == .putBack && transfer.effectiveAllocation == .cyclePlan && transfer.date <= now {
            if let closed = closedSavingCycle(containing: transfer.date, by: today), closed.orthogonalModel != true {
                result.append(PlanDeposit(amount: transfer.amount, date: transfer.date, recordedAt: transfer.date,
                                          isLegacyInvestment: false, affectsSavingsBalance: true))
            }
        }
        for entry in entries where entry.deletedAt == nil {
            if let legacy = legacyInvestmentBuyPosting(for: entry, accountsByID: accountsByID),
               legacy.date <= now,
               let closed = closedSavingCycle(containing: legacy.date, by: today),
               closed.orthogonalModel != true {
                result.append(PlanDeposit(amount: entry.amount, date: legacy.date, recordedAt: entry.recordedAt ?? legacy.date,
                                          isLegacyInvestment: true,
                                          affectsSavingsBalance: legacy.account.includesInSavings(entry, posting: legacy.date)))
                continue
            }
            if entry.nature == .income, entry.intoFixedSavings, entry.planID != nil,
               let account = accountsByID[entry.accountID], account.holdsCash {
                let date = entry.postingDate(for: account.id)
                if date <= now,
                   let closed = closedSavingCycle(containing: date, by: today),
                   closed.orthogonalModel != true {
                    result.append(PlanDeposit(amount: entry.amount, date: date, recordedAt: entry.recordedAt ?? date,
                                              isLegacyInvestment: false,
                                              affectsSavingsBalance: account.includesInSavings(entry, posting: date)))
                }
                continue
            }
            if entry.nature == .transfer, entry.intoFixedSavings,
               accountsByID[entry.accountID]?.holdsCash == true,
               let otherID = entry.otherAccountID, let other = accountsByID[otherID], other.holdsCash {
                let date = entry.postingDate(for: otherID)
                if date <= now,
                   let closed = closedSavingCycle(containing: date, by: today),
                   closed.orthogonalModel != true {
                    result.append(PlanDeposit(amount: entry.amount, date: date, recordedAt: entry.recordedAt ?? date,
                                              isLegacyInvestment: false,
                                              affectsSavingsBalance: other.includesInSavings(entry, posting: date)))
                }
            }
        }
        return result
    }

    func closedSavingCycle(containing posting: Date, by day: Date) -> CycleSaving? {
        savingHistory.first {
            $0.cycleEnd < day && $0.cycleStart <= posting && posting < Dates.addDays(1, to: $0.cycleEnd)
        }
    }

    private enum FixedSavingsChange {
        case delta(Int64)
        case purchase(Entry)
        case refund(originalID: UUID, amount: Int64)
    }

    struct FixedSavingsReplay {
        /// The 存着 balance, never negative.
        var total: Int64
        /// The unclamped running balance after the last posting.
        var raw: Int64
        var requiresDatedEdit: Bool
        var purchaseIsFunded: Bool
        /// Withdrawals the balance could not fund at their time (clamped takes, partly funded purchases).
        var shortage: Int64
    }

    func fixedSavingsActivity(now: Date, checkingPurchase: UUID? = nil) -> FixedSavingsReplay {
        typealias Posting = (date: Date, order: Date, change: FixedSavingsChange)
        var postings: [Posting] = []
        // YHU-33: amounts older versions kept on legacy goals are part of the opening 存着, so the formula's
        // 存着 row and the 存着 page show one number.
        var opening = (fixedSavings ?? 0) + migratedSavingCredit + goals.reduce(Int64(0)) { $0 + max(0, $1.reserved) }
        for cycle in savingHistory {
            let date = Dates.addDays(1, to: cycle.cycleEnd)
            if date <= now {
                let amount = cycle.mergedSavings
                opening -= amount
                postings.append((date, .distantPast, .delta(amount)))
                if let truncated = cycle.reserveTruncated, truncated > 0 {
                    postings.append((date, .distantPast, .delta(-truncated)))
                }
            }
        }

        let accountsByID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let legacyPlanDeposits = planDeposits(accountsByID: accountsByID, now: now, includeClosedLegacyInvestments: true)
        if legacyPlanDeposits.contains(where: { $0.isLegacyInvestment && $0.affectsSavingsBalance }) {
            let ordered = legacyPlanDeposits.sorted {
                if $0.date != $1.date { return $0.date < $1.date }
                return $0.recordedAt < $1.recordedAt
            }
            let today = Dates.day(now)
            var remainingByClosedCycle: [Date: Int64] = [:]
            for deposit in ordered {
                guard let closed = closedSavingCycle(containing: deposit.date, by: today),
                      closed.orthogonalModel != true else { continue }
                let closedRemaining = remainingByClosedCycle[closed.cycleStart, default: closed.depositsApplied ?? 0]
                let applied = min(closedRemaining, deposit.amount)
                remainingByClosedCycle[closed.cycleStart] = closedRemaining - applied
                if deposit.isLegacyInvestment, deposit.affectsSavingsBalance {
                    postings.append((deposit.date, deposit.recordedAt, .delta(applied - deposit.amount)))
                }
            }
        }

        var reserveDrawCount = 0
        var expensePurchasesByID: [UUID: Entry] = [:]
        for entry in entries where entry.deletedAt == nil {
            if let posting = fixedSavingsPosting(for: entry, accountsByID: accountsByID, now: now),
               posting.account.includesInSavings(entry, posting: posting.date) {
                postings.append((posting.date, entry.recordedAt ?? posting.date, .delta(entry.amount)))
            }
            if entry.nature == .expense && entry.fromReserve && entry.date <= now {
                expensePurchasesByID[entry.id] = entry
                reserveDrawCount += 1
                postings.append((entry.date, entry.recordedAt ?? entry.date, .purchase(entry)))
            } else if let posting = investmentBuyPosting(for: entry, accountsByID: accountsByID, now: now),
                      posting.account.includesInSavings(entry, posting: posting.date) {
                reserveDrawCount += 1
                postings.append((posting.date, entry.recordedAt ?? posting.date, .purchase(entry)))
            }
        }
        for refund in entries where refund.deletedAt == nil && refund.nature == .refund && refund.date <= now {
            guard let id = refund.relatedEntryID, let purchase = expensePurchasesByID[id] else { continue }
            let date = max(purchase.date, refund.date)
            let order = max(purchase.recordedAt ?? purchase.date, refund.recordedAt ?? refund.date)
            postings.append((date, order, .refund(originalID: id, amount: refund.amount)))
        }
        for receipt in EntryRecovery.reserveReceipts(in: self, now: now) {
            postings.append((receipt.date, receipt.recordedAt ?? receipt.date, .delta(receipt.amount)))
        }
        for cover in cycleCovers where cover.source == .fromReserve && cover.date <= now {
            postings.append((cover.date, cover.date, .delta(-cover.amount)))
        }
        for transfer in savingsTransfers where transfer.date <= now {
            postings.append((transfer.date, transfer.date, .delta(transfer.delta)))
        }
        for carry in carryReleases where carry.date <= now {
            postings.append((carry.date, carry.date, .delta(-carry.amount)))
        }
        let datedEdits = reserveAdjustments.filter { $0.appliedToSavings == true && $0.date <= now }
        for adjustment in datedEdits {
            postings.append((adjustment.date, .distantFuture, .delta(adjustment.delta)))
        }

        postings.sort {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.order < $1.order
        }
        var balance = opening
        var requiresDatedEdit = reserveDrawCount > 0 || !datedEdits.isEmpty
        var purchaseIsFunded = true
        var shortage: Int64 = 0
        var refundable: [UUID: Int64] = [:]
        for posting in postings {
            switch posting.change {
            case .delta(let amount):
                if amount < 0 {
                    requiresDatedEdit = true
                    let next = balance + amount
                    if next < 0 { shortage += min(-amount, -next) }
                    balance = max(0, next)
                } else {
                    balance += amount
                }
            case .purchase(let entry):
                let used = min(max(0, balance), entry.amount)
                if entry.id == checkingPurchase { purchaseIsFunded = used == entry.amount }
                shortage += entry.amount - used
                refundable[entry.id] = used
                balance -= used
            case .refund(let id, let amount):
                let restored = min(refundable[id, default: 0], amount)
                refundable[id, default: 0] -= restored
                balance += restored
            }
        }
        return FixedSavingsReplay(total: max(0, balance), raw: balance, requiresDatedEdit: requiresDatedEdit,
                                  purchaseIsFunded: purchaseIsFunded, shortage: shortage)
    }

    func canFundReservePurchase(_ purchase: Entry, now: Date) -> Bool {
        // Evaluate the ledger through at least the posting date. Replay checks the
        // balance immediately before this purchase, using its recorded order.
        fixedSavingsActivity(now: max(now, purchase.date), checkingPurchase: purchase.id).purchaseIsFunded
    }

    public func fixedSavingsTotal(now: Date = Dates.now) -> Int64 {
        fixedSavingsActivity(now: now).total
    }

    /// Afterwards `fixedSavingsTotal(now:) == target` always holds (YHU-33).
    public mutating func setFixedSavingsTotal(_ total: Int64, now: Date = Dates.now) {
        let target = max(0, min(Money.limit + migratedSavingCredit, total))
        let activity = fixedSavingsActivity(now: now)
        if fixedSavings == nil { fixedSavings = 0 }
        guard target != activity.total else { return }
        let base = (fixedSavings ?? 0) + migratedSavingCredit + target - activity.total
        if activity.requiresDatedEdit || base < 0 || activity.raw != activity.total {
            // Apply the edit after existing postings. Moving the opening amount
            // would change how much a withdrawal could take before hitting zero,
            // and cannot go below zero when earmarked income alone exceeds the target.
            var adjustment = ReserveAdjustment(date: now, delta: target - activity.raw)
            adjustment.appliedToSavings = true
            reserveAdjustments.append(adjustment)
        } else {
            migratedSavingCredit = min(migratedSavingCredit, base)
            fixedSavings = base - migratedSavingCredit
        }
    }
}
public enum LeftoverChoice: String, Codable, Equatable, Sendable { case keep, save }

public struct CycleSaving: Codable, Equatable, Sendable, Identifiable {
    public var id: Date { cycleStart }
    public var cycleStart: Date
    public var cycleEnd: Date
    public var income: Int64
    public var target: Int64
    public var saved: Int64
    /// Unspent funds explicitly saved, or merged by versions before round 45.
    public var leftover: Int64 = 0
    public var autoSaved: Bool?
    public var settlementAdjustment: Int64?
    /// Deposits credited toward the plan before close.
    var depositsApplied: Int64?
    /// Unfunded shortfall against this cycle's base saving target plus any reserve truncation (做法 B: offered on payday to make up or forgive).
    public var shortfall: Int64?
    /// Amount deducted from prior「存着」at cycle close when net cash fell below prior「存着」(YHU-8).
    public var reserveTruncated: Int64?
    /// Links `leftover` to the dated `SavingsTransfer(.putBack)` posted at confirmation time (YHU-8).
    public var leftoverTransferID: UUID?
    /// True when closed under the YHU-7+ two-layer model (investment buys decoupled from saving plans).
    var orthogonalModel: Bool?
    var savedAtClose: Int64 { saved - (depositsApplied ?? 0) }
    var mergedSavings: Int64 { savedAtClose + (leftoverTransferID == nil ? leftover : 0) }
    public var unspent: Int64?
    public var leftoverChoice: LeftoverChoice?
    /// False when no saving rule existed during the cycle, so a rule set later
    /// is never applied to months before it. Leftover may still have been merged.
    public var tracked = true
    public init(cycleStart: Date, cycleEnd: Date, income: Int64, target: Int64, saved: Int64, leftover: Int64 = 0, tracked: Bool = true, unspent: Int64? = nil, leftoverChoice: LeftoverChoice? = nil, autoSaved: Bool? = nil, settlementAdjustment: Int64? = nil, shortfall: Int64? = nil, reserveTruncated: Int64? = nil, leftoverTransferID: UUID? = nil) {
        self.cycleStart = cycleStart; self.cycleEnd = cycleEnd; self.income = income; self.target = target; self.saved = saved; self.leftover = leftover; self.tracked = tracked
        self.unspent = unspent; self.leftoverChoice = leftoverChoice; self.autoSaved = autoSaved; self.settlementAdjustment = settlementAdjustment; self.shortfall = shortfall
        self.reserveTruncated = reserveTruncated; self.leftoverTransferID = leftoverTransferID
    }
    private enum CodingKeys: String, CodingKey { case cycleStart, cycleEnd, income, target, saved, leftover, tracked, unspent, leftoverChoice, autoSaved, settlementAdjustment, depositsApplied, shortfall, reserveTruncated, leftoverTransferID, orthogonalModel }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cycleStart = try c.decode(Date.self, forKey: .cycleStart); cycleEnd = try c.decode(Date.self, forKey: .cycleEnd)
        income = try c.decode(Int64.self, forKey: .income); target = try c.decode(Int64.self, forKey: .target)
        saved = try c.decode(Int64.self, forKey: .saved); tracked = try c.decodeIfPresent(Bool.self, forKey: .tracked) ?? true
        leftover = try c.decodeIfPresent(Int64.self, forKey: .leftover) ?? 0
        autoSaved = try c.decodeIfPresent(Bool.self, forKey: .autoSaved)
        settlementAdjustment = try c.decodeIfPresent(Int64.self, forKey: .settlementAdjustment)
        depositsApplied = try c.decodeIfPresent(Int64.self, forKey: .depositsApplied)
        shortfall = try c.decodeIfPresent(Int64.self, forKey: .shortfall)
        reserveTruncated = try c.decodeIfPresent(Int64.self, forKey: .reserveTruncated)
        leftoverTransferID = try c.decodeIfPresent(UUID.self, forKey: .leftoverTransferID)
        orthogonalModel = try c.decodeIfPresent(Bool.self, forKey: .orthogonalModel)
        unspent = try c.decodeIfPresent(Int64.self, forKey: .unspent)
        leftoverChoice = try c.decodeIfPresent(LeftoverChoice.self, forKey: .leftoverChoice)
    }
}

public enum EntryHint: Equatable, Sendable {
    /// Separate draft result keeps existing receipt consumers source compatible
    /// until the app adds the destination control and its rendering.
    public enum DraftResult: Equatable, Sendable {
        case fixedSavings(newTotal: Int64)
        case receipt(EntryHint)
    }
    public static func make(ledger: Ledger, draft: EntryDraft, isFixedBill: Bool, now: Date = Dates.now) -> DraftResult {
        if draft.nature == .income && draft.intoFixedSavings {
            var projected = ledger
            var entry = Entry(date: draft.date, amount: draft.amount, nature: draft.nature, accountID: draft.accountID,
                              title: draft.title, intoFixedSavings: true)
            entry.recordedAt = now
            projected.entries.append(entry)
            return .fixedSavings(newTotal: projected.fixedSavingsTotal(now: now))
        }
        return .receipt(make(ledger: ledger, amount: draft.amount, category: draft.category, isFixedBill: isFixedBill,
                             now: now, nature: draft.nature, subcategory: draft.subcategory, partID: draft.partID))
    }
    case normal(after: Int64, over: Bool, part: SpendingPartHint? = nil)
    case restrain(areaTitle: String, countThisWeek: Int, limit: Int?, weekSpent: Int64)
    case big(after: Int64, over: Bool)
    /// Non-expenses use a normal receipt; restraint takes precedence over size.
    public static func make(ledger: Ledger, amount: Int64, category: String, isFixedBill: Bool, now: Date = Dates.now, nature: Nature = .expense, subcategory: String? = nil, partID: UUID? = nil) -> EntryHint {
        let funds = Finance.funds(ledger, now: now)
        let expense = nature == .expense
        var projected = ledger
        var typed = Entry(date: now, amount: amount, nature: nature,
                          accountID: ManualBookkeeping.defaultAccount(in: ledger)?.id ?? UUID(), title: category, category: category)
        typed.subcategory = subcategory; projected.entries.append(typed)
        let value = Finance.spendableBreakdown(projected, now: now)
        let after = value.available
        var sample = Entry(date: now, amount: amount, accountID: UUID(), title: category, category: category)
        sample.subcategory = subcategory
        if expense, let area = ledger.profile.restrain.first(where: { ButlerCards.matches($0, entry: sample, ledger: ledger) }) {
            let usage = area.periodUsage(in: ledger, now: now)
            return .restrain(areaTitle: area.title, countThisWeek: usage.count + 1, limit: area.softLimit?.periodCount, weekSpent: usage.amount + amount)
        }
        if expense && !isFixedBill && amount > max(0, funds.available) / 5 { return .big(after: after, over: value.rawR < 0) }
        var partHint: SpendingPartHint?
        if expense && !isFixedBill && !ledger.spendingParts.isEmpty {
            sample.partID = partID
            let summary = SpendingParts.summary(ledger, now: now)
            let part = SpendingParts.part(for: sample, in: ledger)
            let balance = part.flatMap { p in summary.parts.first { $0.id == p.id } }
            let remaining = balance.map { $0.allowance - $0.spent } ?? summary.unassigned
            partHint = SpendingPartHint(id: part?.id, name: part?.name ?? "没分的", after: remaining - amount,
                overBy: part == nil ? 0 : max(0, amount - remaining))
        }
        return .normal(after: after, over: value.rawR < 0, part: partHint)
    }
}

public struct StoppedSubscription: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var plan: Plan
    public var stoppedAt: Date
    public var resumedAt: Date?
    public init(plan: Plan, stoppedAt: Date) { self.plan = plan; self.stoppedAt = stoppedAt }
}
public struct SavingsLine: Equatable, Identifiable, Sendable {
    public enum Source: String, Sendable { case droppedWish, stoppedSubscription }
    public let source: Source
    public let sourceID: UUID
    public let title: String
    public let amount: Int64
    public let date: Date
    public var id: String { source.rawValue + ":" + sourceID.uuidString + ":" + String(date.timeIntervalSince1970) }
}
public struct SavingsSummary: Equatable, Sendable {
    public let lines: [SavingsLine]
    public var total: Int64 { lines.reduce(0) { $0 + $1.amount } }
}
public enum Savings {
    /// Close only the latest completed cycle; history makes repeated foreground
    /// callbacks idempotent. Rewind anchors and payments to the closing instant.
    public static func closeCycles(_ ledger: inout Ledger, now: Date = Dates.now) {
        BillSetAsides.start(in: &ledger, now: now)
        reopenUnendedCycle(&ledger, now: now)
        let current = Finance.cycleInfo(in: ledger, now: now)
        guard current.lateSince == nil else { return }
        let close = current.start.addingTimeInterval(-0.001)
        let previous = Finance.cycle(in: ledger, now: close)
        // Stored calendar boundaries are instants created in the then-current zone.
        // A later device-zone or anchor change must not reserve an already
        // closed period again. A changed anchor starts closing at its next full,
        // nonoverlapping period, preserving the existing history and balances.
        let alreadyClosed = ledger.savingHistory.contains {
            (abs($0.cycleStart.timeIntervalSince(previous.start)) <= 36 * 3600 &&
                abs($0.cycleEnd.timeIntervalSince(previous.end)) <= 36 * 3600) ||
                ($0.cycleStart <= previous.end && previous.start <= $0.cycleEnd)
        }
        guard previous.end < Dates.day(now), !alreadyClosed else { return }
        let hadCashAccount = ledger.accounts.contains { $0.holdsCash && $0.hasOpeningBalance && $0.opened(onOrBefore: close) }
        if !hadCashAccount {
            let cashAccountIDs = Set(ledger.accounts.lazy.filter(\.holdsCash).map(\.id))
            let hadCashPosting = ledger.entries.contains { entry in
                guard entry.deletedAt == nil else { return false }
                if cashAccountIDs.contains(entry.accountID), entry.date <= close { return true }
                guard entry.nature.paired, let other = entry.otherAccountID, cashAccountIDs.contains(other) else { return false }
                return entry.postingDate(for: other) <= close
            }
            guard hadCashPosting else { return }
        }
        var snapshot = WeeklyLetter.snapshot(ledger, at: close)
        snapshot.entries = ledger.entries
        SpendingParts.closeCycle(&ledger, snapshot: snapshot, close: close, nextStart: current.start)
        let value = Finance.spendableBreakdown(snapshot, now: close)
        let priorReserve = max(0, snapshot.fixedSavingsTotal(now: close))
        let shouldLock = priorReserve + value.remainingSaving
        // Cash held for later bills is still in the account: it never shrinks 存着 or what this period saves.
        let netCash = max(0, value.rawR + value.setAside + shouldLock)
        let targetReserve = value.offersFormula ? min(shouldLock, netCash) : priorReserve + value.savingCovered
        let addedAtClose = max(0, targetReserve - priorReserve)
        let reserveTruncated = value.offersFormula ? max(0, priorReserve - targetReserve) : 0
        let saved = value.depositsApplied + addedAtClose
        let baseRule = snapshot.isSavingSkipped(forCycleStart: previous.start) ? 0 : (snapshot.savingRule?.target(income: value.income) ?? 0)
        let baseTarget = snapshot.effectiveSavingTarget(baseRule, cycleStart: previous.start, now: close)
        Reserve.recordPaybacks(&ledger, cycleStart: previous.start, saved: saved, baseTarget: baseTarget, close: close)
        // A make-up that ran its cycles without being saved returns to the payday question instead of staying due forever.
        let expiredPayback = Reserve.expirePaybacks(&ledger, cycleStart: previous.start, close: close)
        ledger.fixedSavings = (ledger.fixedSavings ?? 0) + addedAtClose
        let planShortfall = (ledger.savingRule != nil && value.offersFormula) ? max(0, baseTarget - saved) : 0
        let totalShortfall = min(Money.limit, planShortfall + reserveTruncated + expiredPayback)
        let shouldPromptLeftover = value.offersFormula && value.available > 0

        // Multi-cycle gap rule: closing a newer cycle settles earlier unanswered leftover
        // prompts as `.keep` and auto-forgives earlier unanswered cycle shortfalls so the
        // user is only prompted about the most recently ended cycle.
        let answeredWithdrawals = Set(ledger.savingsTopupDecisions.flatMap(\.withdrawals) + (ledger.reservePaybacks ?? []).map(\.withdrawal))
        var staleShortfalls: [ReserveWithdrawal] = []
        for index in ledger.savingHistory.indices where ledger.savingHistory[index].cycleStart < previous.start {
            if ledger.savingHistory[index].autoSaved != true && ledger.savingHistory[index].leftoverChoice == nil {
                ledger.savingHistory[index].leftoverChoice = .keep
            }
            if let priorShortfall = ledger.savingHistory[index].shortfall, priorShortfall > 0 {
                let withdrawal = ReserveWithdrawal.cycleShortfall(ledger.savingHistory[index].cycleStart)
                if !answeredWithdrawals.contains(withdrawal) {
                    staleShortfalls.append(withdrawal)
                }
            }
        }
        if !staleShortfalls.isEmpty {
            ledger.savingsTopupDecisions.append(SavingsTopupDecision(id: UUID(), withdrawals: staleShortfalls,
                                                                     date: current.start, amount: 0, transferID: nil))
        }

        var record = CycleSaving(cycleStart: previous.start, cycleEnd: previous.end, income: value.income,
            target: value.plannedSaving, saved: saved, leftover: 0, tracked: ledger.savingRule != nil,
            unspent: value.available, leftoverChoice: shouldPromptLeftover ? nil : .keep,
            shortfall: totalShortfall > 0 ? totalShortfall : nil,
            reserveTruncated: reserveTruncated > 0 ? reserveTruncated : nil)
        record.orthogonalModel = true
        if value.depositsApplied > 0 { record.depositsApplied = value.depositsApplied }
        ledger.savingHistory.append(record)
    }

    /// A payday recorded by mistake closes its period at once. Deleting it, or moving it to a later day, rolls the
    /// period boundary back: the period that close recorded has not ended after all. Its close is undone, as long as
    /// nobody acted on it yet (no leftover moved into 存着, no shortfall answered), so the period closes again,
    /// once, when it really ends (YHU-37). An answered close stays, and 还能花 does not ask for its saving again.
    public static func reopenUnendedCycle(_ ledger: inout Ledger, now: Date = Dates.now) {
        guard let index = ledger.savingHistory.indices.max(by: { ledger.savingHistory[$0].cycleStart < ledger.savingHistory[$1].cycleStart }) else { return }
        let record = ledger.savingHistory[index]
        let current = Finance.cycleInfo(in: ledger, now: now)
        let tolerance: TimeInterval = 36 * 3600
        // Only a period that starts where the closed one started again: an anchor change reshapes periods
        // differently and keeps its history (see `closeCycles`).
        guard ledger.cycleAnchor != .calendarMonth, abs(current.start.timeIntervalSince(record.cycleStart)) <= tolerance,
              Dates.day(record.cycleEnd) >= Dates.day(current.start), record.leftoverTransferID == nil else { return }
        let shortfall = ReserveWithdrawal.cycleShortfall(record.cycleStart)
        guard !ledger.savingsTopupDecisions.contains(where: { $0.withdrawals.contains(shortfall) }),
              !(ledger.reservePaybacks ?? []).contains(where: { $0.withdrawal == shortfall }) else { return }
        let closedAt = Dates.addDays(1, to: Dates.day(record.cycleEnd))
        ledger.fixedSavings = (ledger.fixedSavings ?? 0) - record.savedAtClose
        if var rows = ledger.reservePaybacks {
            for row in rows.indices {
                rows[row].payments = rows[row].payments.map { payments in
                    payments.filter { abs($0.cycleStart.timeIntervalSince(record.cycleStart)) > tolerance }
                }
                if let closed = rows[row].closedAt, abs(closed.timeIntervalSince(closedAt)) <= tolerance { rows[row].closedAt = nil }
            }
            ledger.reservePaybacks = rows
        }
        // The carry was worked out from the period that is open again; it is worked out anew when it closes.
        if let carry = ledger.partCarryCycleStart, abs(carry.timeIntervalSince(closedAt)) <= tolerance {
            ledger.partCarry = [:]; ledger.partCarryCycleStart = nil
        }
        ledger.savingHistory.remove(at: index)
    }

    public static func pendingLeftover(in ledger: Ledger) -> CycleSaving? {
        guard let latest = ledger.savingHistory.max(by: { $0.cycleStart < $1.cycleStart }) else { return nil }
        guard latest.autoSaved != true, latest.leftoverChoice == nil, (latest.unspent ?? 0) > 0 else { return nil }
        return latest
    }

    /// Maximum amount from a closed cycle's leftover that can currently be moved into「存着」.
    public static func savableLeftover(for cycle: CycleSaving, in ledger: Ledger, now: Date = Dates.now) -> Int64 {
        guard let unspent = cycle.unspent, unspent > 0 else { return 0 }
        return min(unspent, Finance.funds(ledger, now: now).available)
    }

    public static func resolveLeftover(cycleStart: Date, choice: LeftoverChoice, amount: Int64? = nil, in ledger: inout Ledger, now: Date = Dates.now) throws {
        guard let index = ledger.savingHistory.firstIndex(where: { abs($0.cycleStart.timeIntervalSince(cycleStart)) <= 36 * 3600 }),
              ledger.savingHistory[index].leftoverChoice == nil, let unspent = ledger.savingHistory[index].unspent, unspent > 0 else {
            throw YubaiError.invalid("攒钱的金额或周期无效。")
        }
        var next = ledger
        if choice == .save {
            let target = amount ?? unspent
            let funds = Finance.funds(next, now: now)
            guard target > 0, target <= unspent, target <= funds.available,
                  funds.fixedSavingsTotal <= Money.limit - target,
                  funds.fixedSavingsTotal + funds.savingTarget <= Money.limit - target else {
                throw YubaiError.invalid("还能花的金额不够。")
            }
            let transfer = SavingsTransfer(id: UUID(), date: now, cycleStart: funds.cycleStart,
                                           direction: .putBack, amount: target, fromSetAside: 0, allocation: nil)
            next.savingsTransfers.append(transfer)
            next.savingHistory[index].leftover = target
            next.savingHistory[index].leftoverTransferID = transfer.id
            SpendingParts.releaseCarry(target, in: &next)
        }
        next.savingHistory[index].leftoverChoice = choice
        next.updatedAt = max(next.updatedAt, now)
        try next.validate(); ledger = next
    }

    /// Half-open [from, to). A stopped subscription accrues on each elapsed due
    /// date, never as an annualized estimate or as a future saving.
    public static func summary(ledger: Ledger, from: Date, to: Date, now: Date = Dates.now) -> SavingsSummary {
        let to = min(to, now.addingTimeInterval(0.001))
        guard from < to else { return SavingsSummary(lines: []) }
        var lines = ledger.wishlist.compactMap { wish -> SavingsLine? in
            guard wish.status == .dropped, let date = wish.droppedAt, date >= from, date < to else { return nil }
            return SavingsLine(source: .droppedWish, sourceID: wish.id, title: wish.title, amount: wish.amount, date: date)
        }
        var stopped = ledger.stoppedSubscriptions
        let captured = Set(stopped.map { $0.plan.id })
        // Older fixed-flow stops have an explicit timestamp, but no snapshot.
        for var plan in ledger.plans where !captured.contains(plan.id) {
            guard let date = plan.stoppedAt, SubscriptionCheck.eligible(plan, ledger: ledger) else { continue }
            if plan.endDate == date { plan.endDate = nil }
            stopped.append(StoppedSubscription(plan: plan, stoppedAt: date))
        }
        for stop in stopped {
            let plan = stop.plan
            guard SubscriptionCheck.eligible(plan, ledger: ledger) else { continue }
            let schedule = plan.schedule(through: plan.frequency.advance(to, by: 1))
            for (index, item) in schedule.enumerated() {
                let due = item.date
                guard due > stop.stoppedAt, due >= from, due < to, stop.resumedAt.map({ due < $0 }) ?? true else { continue }
                let next = index + 1 < schedule.count ? schedule[index + 1].date : plan.frequency.advance(due, by: 1)
                let paid = ledger.activeEntries.contains { entry in
                    guard entry.nature == .expense, entry.date <= now else { return false }
                    if entry.planID == plan.id, let occurrence = entry.occurrence, Dates.day(occurrence) == Dates.day(due) { return true }
                    // An unlinked charge by the same merchant also disproves a saving.
                    return entry.date >= Dates.day(due) && entry.date < next && CategoryMemory.key(entry.title) == CategoryMemory.key(plan.title)
                        && (plan.accountID == nil || plan.accountID == entry.accountID)
                }
                if !paid { lines.append(SavingsLine(source: .stoppedSubscription, sourceID: stop.id, title: plan.title, amount: plan.amount, date: due)) }
            }
        }
        return SavingsSummary(lines: lines.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date })
    }
    public static func total(ledger: Ledger, now: Date = Dates.now) -> Int64 {
        summary(ledger: ledger, from: Date(timeIntervalSince1970: -2_208_988_800), to: now.addingTimeInterval(0.001), now: now).total
    }
}

public struct SubscriptionCandidate: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var amount: Int64
    public var frequency: Frequency
    public var planID: UUID?
    public var entryIDs: [UUID]
}
/// Shared schedule validation for import recurring detection and subscription checks.
public enum RecurringDetection {
    public static func matches(_ rows: [Entry], frequency: Frequency) -> Bool {
        guard frequency != .once, rows.count >= 3, let first = rows.first else { return false }
        for (index, row) in rows.enumerated() {
            let expected = frequency.advance(Dates.day(first.date), by: index)
            let gap = Dates.calendar.dateComponents([.day], from: expected, to: Dates.day(row.date)).day ?? 99
            if abs(gap) > 3 { return false }
        }
        return true
    }
}
public enum SubscriptionAnswer: String, Sendable { case stillUsing, stop }
public enum SubscriptionCheck {
    static func eligible(_ plan: Plan, ledger: Ledger) -> Bool {
        !plan.inflow && plan.nature == .expense && plan.frequency != .once && plan.amount > 0 && plan.amount <= 20_000
    }
    public static func candidates(ledger: Ledger, now: Date = Dates.now) -> [SubscriptionCandidate] {
        let month = String(Dates.text(now).prefix(7)); let payments = FixedFlowPayments(in: ledger, now: now)
        var result = ledger.plans.compactMap { plan -> SubscriptionCandidate? in
            let id = "plan:" + plan.id.uuidString
            guard eligible(plan, ledger: ledger), payments.amount(for: plan) <= 20_000, plan.active,
                  plan.stoppedAt == nil, plan.endDate.map({ $0 > now }) ?? true,
                  plan.schedule(through: Dates.addDays(366, to: now)).contains(where: { $0.date >= Dates.day(now) }),
                  ledger.subscriptionChecks[id] != month else { return nil }
            return SubscriptionCandidate(id: id, title: plan.title, amount: payments.amount(for: plan), frequency: plan.frequency, planID: plan.id, entryIDs: [])
        }
        let rows = ledger.activeEntries.filter { $0.nature == .expense && $0.amount <= 20_000 && $0.date <= now && $0.planID == nil && $0.rentID == nil && $0.relatedEntryID == nil && $0.otherAccountID == nil }
        let groups = Dictionary(grouping: rows) { $0.accountID.uuidString + ":" + CategoryMemory.key($0.title) }
        for group in groups.values {
            let rows = group.sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
            guard let first = rows.first, let latest = rows.last, !CategoryMemory.key(first.title).isEmpty,
                  let frequency = [Frequency.weekly, .monthly, .quarterly, .yearly].first(where: { RecurringDetection.matches(rows, frequency: $0) }),
                  now <= Dates.addDays(3, to: frequency.advance(latest.date, by: 1)),
                  !ledger.plans.contains(where: { CategoryMemory.key($0.title) == CategoryMemory.key(first.title) && ($0.accountID == nil || $0.accountID == first.accountID) }) else { continue }
            let id = "merchant:" + LedgerCodec.checksum(Data((first.accountID.uuidString + ":" + CategoryMemory.key(first.title)).utf8))
            guard ledger.subscriptionChecks[id] != month else { continue }
            result.append(SubscriptionCandidate(id: id, title: latest.title, amount: latest.amount, frequency: frequency, planID: nil, entryIDs: rows.map(\.id)))
        }
        return result.sorted { $0.id < $1.id }
    }
    public static func answer(_ candidate: SubscriptionCandidate, choice: SubscriptionAnswer, in ledger: inout Ledger, now: Date = Dates.now) throws {
        guard candidates(ledger: ledger, now: now).contains(candidate) else { throw YubaiError.invalid("这项固定收付已经变了，请刷新每周来信。") }
        var next = ledger
        if choice == .stop {
            var items: [ChangeItem] = []
            let id: UUID
            if let planID = candidate.planID { id = planID }
            else {
                let rows = candidate.entryIDs.compactMap { entryID in ledger.activeEntries.first { $0.id == entryID } }.sorted { $0.date < $1.date }
                guard let first = rows.first else { throw YubaiError.invalid("找不到原记录。") }
                var plan = Plan(title: candidate.title, amount: candidate.amount, dueDate: Dates.day(first.date), frequency: candidate.frequency, category: first.category)
                plan.accountID = first.accountID; Plan.settleHistory(&plan, linking: rows)
                id = plan.id; items.append(.addPlan(plan))
                items += rows.enumerated().map { index, entry in .linkPlan(entry: entry.id, plan: id, occurrence: candidate.frequency.advance(plan.dueDate, by: index)) }
            }
            items.append(.endPlan(id, now))
            var change = ChangeSet(source: "用户操作", reason: "停掉「\(candidate.title)」", items: items); change.createdAt = now
            try change.apply(to: &next)
        }
        next.subscriptionChecks[candidate.id] = String(Dates.text(now).prefix(7))
        next.updatedAt = max(now, next.updatedAt); try next.validate(); ledger = next
    }
}
