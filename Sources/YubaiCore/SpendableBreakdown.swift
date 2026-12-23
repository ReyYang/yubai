import Foundation

public struct SpendableRow: Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case balance, debt, savings, saving, bills, setAside, nextCycle }
    public var kind: Kind
    public var id: String { kind.rawValue }
    /// Signed contribution to 还能花. The saving row shows the plan still to be funded.
    public var amount: Int64
    public var originalAmount: Int64
    public var occurrences: [Occurrence] = []
    public var transferIDs: [UUID] = []
    public var coverIDs: [UUID] = []
    public var accountIDs: [UUID] = []
    public var paybackIDs: [UUID] = []
    /// `.setAside`: the later payments this row holds a part of.
    public var setAsides: [BillSetAside] = []
    /// `.nextCycle`: the income received early and marked 计入下周期.
    public var entryIDs: [UUID] = []
    public var setting: SavingRule? = nil
    public var title: String {
        switch kind {
        case .balance: "现金余额"
        case .debt: "信用卡欠款"
        case .savings: "存着"
        case .saving: "这个月要攒"
        case .bills: "还要付"
        case .setAside: setAsides.count == 1 ? "留给" + setAsides[0].title : "留给 \(setAsides.count) 笔账单"
        case .nextCycle: "计入下周期"
        }
    }
}

public struct SpendableBreakdown: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case normal
        /// 还能花 below zero. 先攒 is never used to cover it automatically.
        case deficit(amount: Int64, bill: Occurrence?)
        case spentFallback
    }
    public struct WaterBar: Equatable, Sendable {
        public var fill: Double
        public var tick: Double
        public var fast: Bool
    }
    public var cycleStart: Date
    public var cycleEnd: Date
    public var asOf: Date = .distantPast
    public var rows: [SpendableRow]
    public var state: State
    /// Signed 还能花; negative means overspent. Use available/headlineAmount for display.
    public var rawR: Int64
    public var income: Int64
    /// Bills counted in income, including receipts assigned to this cycle after posting.
    public internal(set) var incomeEntryIDs: Set<UUID> = []
    public var plannedSaving: Int64
    /// Portion of `plannedSaving` coming from prior-cycle shortfall/withdrawal make-ups (含补上期).
    public var paybackSaving: Int64 = 0
    /// Deposits credited toward this cycle's saving plan so far.
    public internal(set) var depositsApplied: Int64 = 0
    public var remainingSaving: Int64 { max(0, plannedSaving - depositsApplied) }
    public var billsRest: Int64
    /// Held out of 还能花 for payments due in a later period (`BillSetAsides`); not part of `billsRest`.
    public internal(set) var setAside: Int64 = 0
    public var spent: Int64
    /// The part of `spent` the pace forecast reads: everyday spending only. Fixed flows and rent were reserved in
    /// 还要付 before they were paid, and money advanced for others comes back (YHU-37).
    public var paceSpent: Int64 = 0
    /// Bills counted in spending after applying reserve and refund rules.
    public internal(set) var spentEntryIDs: Set<UUID> = []
    public var headlineAmount: Int64
    public var waterBar: WaterBar?
    public var bills: [FixedFlowOccurrence] = []
    public var incoming: [Occurrence] = []
    public var available: Int64 { max(0, rawR) }
    public var showsSpendableDeficit: Bool {
        if case .deficit = state { return true }
        return false
    }
    public var spendableDisplayAmount: Int64 { showsSpendableDeficit ? deficit : available }
    /// 超支: how far 还能花 is below zero.
    public var deficit: Int64 { max(0, -rawR) }
    /// How much of the unfulfilled plan the current cash can cover.
    public var savingCovered: Int64 { min(remainingSaving, max(0, remainingSaving + rawR + setAside)) }
    public var offersFormula: Bool { state != .spentFallback }
    public var headlineTitle: String {
        switch state { case .deficit: "超支"; case .spentFallback: "这个月花了"; default: "还能花" }
    }
    public var daysTotal: Int { max(1, (Dates.calendar.dateComponents([.day], from: cycleStart, to: cycleEnd).day ?? 0) + 1) }
    public var daysLeft: Int { max(1, (Dates.calendar.dateComponents([.day], from: Dates.day(asOf), to: cycleEnd).day ?? 0) + 1) }
    public var interval: DateInterval { DateInterval(start: cycleStart, end: Dates.addDays(1, to: cycleEnd)) }
    public var billCount: Int { rows.first { $0.kind == .bills }?.occurrences.count ?? 0 }
    public var billsPaid: Int { bills.filter { $0.state == .paid }.count }
    public var saving: Int64 { remainingSaving }
    public var savingRuleTarget: Int64 { plannedSaving }
    static let empty = Self(cycleStart: .distantPast, cycleEnd: .distantPast, rows: [], state: .spentFallback,
                            rawR: 0, income: 0, plannedSaving: 0, billsRest: 0, spent: 0, headlineAmount: 0)
}

extension Finance {
    public static func spendableBreakdown(_ ledger: Ledger, now: Date = Dates.now) -> SpendableBreakdown { funds(ledger, now: now).spendable }

    static func plannedSaving(in ledger: Ledger, income: Int64, cycleStart: Date, now: Date) -> Int64 {
        let base = ledger.isSavingSkipped(forCycleStart: cycleStart) ? 0 : (ledger.savingRule?.target(income: income) ?? 0)
        let rule = base + Reserve.paybackAmounts(ledger, cycleStart: cycleStart, now: now).reduce(0) { $0 + $1.amount }
        return ledger.effectiveSavingTarget(rule, cycleStart: cycleStart, now: now)
    }

    static func periodSpending(for entry: Entry, in ledger: Ledger, entriesByID: [UUID: Entry]) -> Int64? {
        guard entry.deletedAt == nil, entry.kind != .adjustment,
              entry.nature == .expense || entry.nature == .refund else { return nil }
        let original = entry.relatedEntryID.flatMap { entriesByID[$0] } ?? entry
        let source = entry.nature == .refund ? original : entry
        guard !source.fromReserve else { return nil }
        if entry.nature == .refund, EntryRecovery.goesToReserve(entry) {
            return nil
        }
        return EntryRecovery.spendableAmount(entry, original: original, in: ledger)
    }

    static func savingIncome(in ledger: Ledger, cycle: CycleInfo, now: Date, cashAccountIDs: Set<UUID>) -> Int64 {
        savingIncomeEntries(in: ledger, cycle: cycle, now: now, cashAccountIDs: cashAccountIDs).reduce(0) { $0 + $1.amount }
    }

    private static func savingIncomeEntries(in ledger: Ledger, cycle: CycleInfo, now: Date, cashAccountIDs: Set<UUID>) -> some Sequence<Entry> {
        let today = Dates.day(now)
        let cycleStartDay = Dates.day(cycle.start)
        let cycleEndDay = Dates.day(cycle.end)
        return ledger.entries.lazy.filter { entry in
            guard entry.deletedAt == nil, entry.date <= now, entry.kind != .adjustment,
                  entry.nature == .income, !entry.intoFixedSavings, cashAccountIDs.contains(entry.accountID) else { return false }
            if let deferred = entry.countsFromCycleStart {
                let effective = Dates.day(deferred)
                return effective >= cycleStartDay && effective <= cycleEndDay && effective <= today
            }
            return entry.date >= cycle.start
        }
    }

    /// Income already in a cash account but marked 计入下周期: until its period starts it is held out of
    /// 还能花 and out of the net cash a close counts, so it neither hides this period's shortfall nor is
    /// offered as this period's leftover (YHU-37).
    static func deferredIncome(in ledger: Ledger, now: Date, cashAccountIDs: Set<UUID>) -> [Entry] {
        let today = Dates.day(now)
        return ledger.entries.filter { entry in
            guard entry.deletedAt == nil, entry.date <= now, entry.kind != .adjustment, entry.nature == .income,
                  !entry.intoFixedSavings, cashAccountIDs.contains(entry.accountID), let deferred = entry.countsFromCycleStart else { return false }
            return Dates.day(deferred) > today
        }
    }

    /// A period already closed into history (a payday recorded by mistake, then deleted or moved later, rolls the
    /// period back to the start of one that closed, and somebody already answered that close) has had its saving set
    /// aside once; it is not asked for again (YHU-37). A period that only overlaps an old one after an anchor change
    /// is a new period and saves as usual.
    static func savingAlreadyClosed(in ledger: Ledger, cycle: CycleInfo) -> Bool {
        // Same start, different end: the record closed this period at a payday that no longer ends it. A snapshot of
        // the closed period itself (same start and end) is the period that record describes and still shows its plan.
        ledger.savingHistory.contains {
            abs($0.cycleStart.timeIntervalSince(cycle.start)) <= 36 * 3600 && abs($0.cycleEnd.timeIntervalSince(cycle.end)) > 36 * 3600
        }
    }

    /// Spending the pace forecast counts: no fixed flow or rent payment (already reserved in 还要付), and no
    /// share still waiting to come back from others.
    static func paceSpending(for entry: Entry, amount: Int64, entriesByID: [UUID: Entry]) -> Int64 {
        let original = entry.relatedEntryID.flatMap { entriesByID[$0] } ?? entry
        let source = entry.nature == .refund ? original : entry
        guard source.planID == nil, source.rentID == nil else { return 0 }
        // A bill paid for others counts only its own share; the money coming back, and each receipt of it, does not.
        if source.pendingRecovery != nil {
            return entry.nature == .expense ? max(0, amount - EntryRecovery.pendingAmount(for: entry)) : 0
        }
        return amount
    }

    static func makeSpendableBreakdown(_ ledger: Ledger, now: Date, cycle: CycleInfo, commitments: [Occurrence], setAsides: [BillSetAside],
                                       cashAccounts: [Account], cash: Int64, debt: Int64, savings: Int64) -> SpendableBreakdown {
        let lookup = Dictionary(uniqueKeysWithValues: ledger.entries.map { ($0.id, $0) })
        let accountsByID = Dictionary(uniqueKeysWithValues: ledger.accounts.map { ($0.id, $0) })
        var income: Int64 = 0
        var incomeEntryIDs: Set<UUID> = []
        for entry in savingIncomeEntries(in: ledger, cycle: cycle, now: now, cashAccountIDs: Set(cashAccounts.map(\.id))) {
            income += entry.amount
            incomeEntryIDs.insert(entry.id)
        }
        var spent: Int64 = 0, paceSpent: Int64 = 0
        var spentEntryIDs: Set<UUID> = []
        for entry in ledger.entries where entry.date >= cycle.start && entry.date <= now {
            guard let amount = periodSpending(for: entry, in: ledger, entriesByID: lookup) else { continue }
            spent += amount
            paceSpent += paceSpending(for: entry, amount: amount, entriesByID: lookup)
            spentEntryIDs.insert(entry.id)
        }
        let paybacks = Reserve.paybackAmounts(ledger, cycleStart: cycle.start, now: now)
        let paybackTotal = paybacks.reduce(Int64(0)) { $0 + $1.amount }
        let planned = savingAlreadyClosed(in: ledger, cycle: cycle) ? 0 : plannedSaving(in: ledger, income: income, cycleStart: cycle.start, now: now)
        let deferred = deferredIncome(in: ledger, now: now, cashAccountIDs: Set(cashAccounts.map(\.id)))
        let held = deferred.reduce(Int64(0)) { $0 + $1.amount }
        let periodEnd = Dates.addDays(1, to: cycle.end)
        let today = Dates.day(now)
        let deposited = ledger.planDeposits(accountsByID: accountsByID, now: now)
            .filter {
                $0.date >= cycle.start && $0.date < periodEnd && ledger.closedSavingCycle(containing: $0.date, by: today) == nil
            }.reduce(Int64(0)) { $0 + $1.amount }
        let depositsApplied = min(planned, deposited)
        let remaining = planned - depositsApplied
        let bills = commitments.reduce(Int64(0)) { $0 + $1.amount }
        let setAside = setAsides.reduce(Int64(0)) { $0 + $1.reserved }
        let raw = cash - debt - max(0, savings) - remaining - bills - setAside - held
        let deficit = max(0, -raw)
        let known = ledger.lastReconciledAt != nil || cashAccounts.contains(where: \.hasOpeningBalance)
        let state: SpendableBreakdown.State = !known ? .spentFallback : deficit > 0 ? .deficit(amount: deficit, bill: commitments.first) : .normal
        let totalDays = max(1, (Dates.calendar.dateComponents([.day], from: cycle.start, to: cycle.end).day ?? 0) + 1)
        let elapsed = (Dates.calendar.dateComponents([.day], from: cycle.start, to: Dates.day(now)).day ?? 0) + 1
        let elapsedDays = min(totalDays, max(0, elapsed))
        let tick = Double(elapsedDays) / Double(totalDays)
        // The bar and its 快 warning read everyday spending only: a rent paid on day two was reserved all along.
        let freeTotal = raw + paceSpent
        let fill = freeTotal > 0 ? min(1, max(0, Double(paceSpent) / Double(freeTotal))) : paceSpent > 0 || raw < 0 ? 1.0 : 0.0
        // Fast = spending ahead of the calendar by more than a margin: 15% of the period, wider in its first
        // days (40% on day one, easing to 15% by day four) so one early purchase does not sound the alarm.
        let margin = 3 + max(0, 4 - elapsedDays) * 5 / 3
        let fast = fill >= 1 || (freeTotal > 0 && paceSpent > 0 && Decimal(paceSpent) * Decimal(totalDays) * 20 > Decimal(freeTotal) * (Decimal(elapsedDays) * 20 + Decimal(totalDays) * Decimal(margin)))
        var rows = [SpendableRow(kind: .balance, amount: cash, originalAmount: cash, accountIDs: cashAccounts.map(\.id))]
        if debt != 0 { rows.append(SpendableRow(kind: .debt, amount: -debt, originalAmount: debt)) }
        if savings > 0 { rows.append(SpendableRow(kind: .savings, amount: -savings, originalAmount: savings)) }
        if remaining > 0 {
            rows.append(SpendableRow(kind: .saving, amount: -remaining, originalAmount: remaining,
                transferIDs: ledger.savingsTransfers.filter { $0.date >= cycle.start && $0.date <= now && ($0.fromSetAside > 0 || $0.countsTowardPlan) }.map(\.id),
                coverIDs: ledger.cycleCovers.filter { $0.source == .saveLess && $0.cycleStart == cycle.start && $0.date <= now }.map(\.id),
                paybackIDs: paybacks.map(\.id),
                setting: ledger.savingRule))
        }
        if bills != 0 { rows.append(SpendableRow(kind: .bills, amount: -bills, originalAmount: bills, occurrences: commitments)) }
        if setAside > 0 { rows.append(SpendableRow(kind: .setAside, amount: -setAside, originalAmount: setAside, setAsides: setAsides)) }
        if held != 0 { rows.append(SpendableRow(kind: .nextCycle, amount: -held, originalAmount: held, entryIDs: deferred.map(\.id))) }
        return SpendableBreakdown(cycleStart: cycle.start, cycleEnd: cycle.end, asOf: now, rows: rows, state: state, rawR: raw,
            income: income, incomeEntryIDs: incomeEntryIDs, plannedSaving: planned, paybackSaving: min(planned, paybackTotal), depositsApplied: depositsApplied,
            billsRest: bills, setAside: setAside, spent: spent, paceSpent: paceSpent, spentEntryIDs: spentEntryIDs,
            headlineAmount: !known ? max(0, spent) : deficit > 0 ? deficit : max(0, raw),
            waterBar: known ? .init(fill: fill, tick: tick, fast: fast) : nil)
    }
}

extension Finance {
    /// Bill drill-down and the formula use the same period result.
    public static func formula(_ ledger: Ledger, now: Date) -> SpendableBreakdown {
        var value = spendableBreakdown(ledger, now: now)
        var cursor = Dates.calendar.dateInterval(of: .month, for: value.cycleStart)!.start
        while cursor < value.interval.end {
            value.bills += FixedFlows.month(containing: cursor, in: ledger, asOf: now).occurrences.filter {
                !$0.inflow && $0.date >= value.cycleStart && $0.date < value.interval.end
            }
            cursor = Dates.addMonths(1, to: cursor)
        }
        let shown = Set(value.bills.map(\.id))
        for bill in value.rows.first(where: { $0.kind == .bills })?.occurrences ?? [] where !shown.contains(bill.id) {
            value.bills.append(FixedFlowOccurrence(id: bill.id, title: bill.title, date: bill.date,
                state: Dates.day(bill.date) <= Dates.day(now) ? .due : .upcoming, amount: bill.amount,
                planID: bill.planID, rentID: bill.rentID, inflow: false, autoPay: false, installment: nil, estimated: false))
        }
        value.bills.sort { ($0.state == .paid) != ($1.state == .paid) ? $0.state != .paid : $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
        value.incoming = occurrences(in: ledger, now: now, days: max(1, (Dates.calendar.dateComponents([.day], from: Dates.day(now), to: value.cycleEnd).day ?? 0) + 1)).filter { $0.inflow && Dates.day($0.date) <= value.cycleEnd }
        return value
    }
}

extension SpendableBreakdown {
    public var start: Date { cycleStart }
    public var end: Date { cycleEnd }
    public var budget: Int64 { rawR + spent }
}
