import Foundation

/// Which rows a ledger change saved or deleted, so the list animates only those rows.
public struct MotionEntryChange: Equatable, Sendable {
    public let saved: Set<UUID>
    public let deleted: Set<UUID>
    public init(previous: [UUID], previousActive: [UUID], currentActive: [UUID]) {
        saved = Set(currentActive).subtracting(previous)
        deleted = Set(previousActive).subtracting(currentActive)
    }
}
