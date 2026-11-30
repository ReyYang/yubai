import Foundation
import YubaiCore

/// Checkpoint preparation computes every costly home input on the disk worker.
struct LedgerDerivedSnapshot: Sendable {
    let at: Date, expires: Date
    let zone: TimeZone
    let funds: Funds
    let entries: [Entry]
    let entriesByID: [UUID: Entry]
    let fixedMonth: FixedFlowMonth
    let progress: [RestrainProgress]
    let visibility: SavingCardVisibility.Snapshot
    let formula: SpendableBreakdown
    let organizingBatchIDs: Set<UUID>
    init(_ ledger: Ledger, now: Date = Dates.now, organizingBatchIDs: Set<UUID> = []) {
        self.organizingBatchIDs = organizingBatchIDs
        at = now; zone = .current
        var expiry = Dates.addDays(1, to: Dates.day(now))
        for entry in ledger.entries where entry.deletedAt == nil {
            if entry.date > now { expiry = min(expiry, entry.date) }
            if let date = entry.otherDate, date > now { expiry = min(expiry, date) }
        }
        for account in ledger.accounts {
            let stale = account.anchorDate.addingTimeInterval(14 * 86400)
            let boundary = Date(timeIntervalSinceReferenceDate: stale.timeIntervalSinceReferenceDate.nextUp)
            if boundary > now { expiry = min(expiry, boundary) }
        }
        expires = expiry
        funds = Finance.funds(ledger, now: now)
        entries = ledger.entries.sorted { $0.date > $1.date }
        entriesByID = Dictionary(uniqueKeysWithValues: ledger.entries.map { ($0.id, $0) })
        fixedMonth = FixedFlows.month(containing: now, in: ledger, asOf: now)
        formula = Finance.formula(ledger, now: now)
        progress = RestrainProgress.current(ledger: ledger, now: now)
        visibility = SavingCardVisibility.snapshot(in: ledger, organizingBatchIDs: organizingBatchIDs, progress: progress,
                                                  fallbackEntryCount: { UnsortedGroups.entries(for: $0, in: ledger).count })
    }
}

/// One cached value per AppStore derived property, valid for one funds timestamp.
final class TimedSlot<Value> {
    private var stored: (at: Date, value: Value)?
    func value(at: Date, compute: () -> Value) -> Value {
        if let stored, stored.at == at { return stored.value }
        let value = compute(); stored = (at, value); return value
    }
    func prime(at: Date, _ value: Value) { stored = (at, value) }
    func clear() { stored = nil }
}
