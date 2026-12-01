import Foundation

public extension LedgerOperations {
    enum CategoryEditDirection: Equatable, Sendable {
        case inflow, outflow
    }

    /// Returns the category direction, or nil if the selection cannot be recategorized together.
    static func categoryEditDirection(for ids: Set<UUID>, in ledger: Ledger) -> CategoryEditDirection? {
        guard !ids.isEmpty else { return nil }
        let entries = ledger.activeEntries.filter { ids.contains($0.id) }
        guard entries.count == ids.count, let first = entries.first,
              entries.allSatisfy({ !$0.nature.paired && $0.relatedEntryID == nil
                  && $0.nature.categoryIncome == first.nature.categoryIncome }) else { return nil }
        // A refund takes expense categories, like single-bill editing.
        return first.nature.categoryIncome ? .inflow : .outflow
    }
}

public extension EntryRecovery {
    /// Deletes a selection atomically and returns the IDs for one undo.
    @discardableResult
    static func delete(_ ids: Set<UUID>, from ledger: inout Ledger, now: Date) throws -> Set<UUID> {
        var next = ledger
        var deleted: Set<UUID> = []
        for id in ids where !deleted.contains(id) {
            deleted.formUnion(try delete(id, from: &next, now: now))
        }
        ledger = next
        return deleted
    }
}
