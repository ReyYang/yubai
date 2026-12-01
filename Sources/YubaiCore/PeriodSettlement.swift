import Foundation

public struct CarryRelease: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sourceCycleStart: Date
    public var cycleStart: Date
    public var date: Date
    public var amount: Int64
}

public struct PeriodReconciliation: Codable, Equatable, Sendable {
    public var cycleStart: Date
    public var date: Date
    public var floor: Int64
    public var entryIDs: [UUID]
}

extension Ledger {
    func validatePeriodState() throws {
        func date(_ d: Date) -> Bool { (-2_208_988_800...7_258_118_400).contains(d.timeIntervalSince1970) }
        guard spendableModelVersion.map({ $0 == 1 }) ?? true,
              (0...Int64.max / 4).contains(migratedSavingCredit), spendableModelVersion != nil || migratedSavingCredit == 0,
              carryReleases.count <= 100_000, Set(carryReleases.map(\.id)).count == carryReleases.count,
              Set(carryReleases.map(\.sourceCycleStart)).count == carryReleases.count,
              carryReleases.allSatisfy({ row in date(row.date) && date(row.cycleStart) && (1...Money.limit).contains(row.amount) &&
                  savingHistory.contains { $0.cycleStart == row.sourceCycleStart && $0.autoSaved == true && $0.leftover == row.amount } }),
              periodReconciliations.count <= 100_000,
              Set(periodReconciliations.map(\.cycleStart)).count == periodReconciliations.count,
              periodReconciliations.allSatisfy({ date($0.cycleStart) && date($0.date) && (0...Money.limit).contains($0.floor) }),
              lastReconciledAt.map(date) ?? true else { throw YubaiError.invalid("周期结余或对账记录无效。") }
    }
}
