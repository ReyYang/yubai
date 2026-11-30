import Foundation

struct MotionEntryChange {
    let saved: Set<UUID>
    let deleted: Set<UUID>
    init(previous: [UUID], previousActive: [UUID], currentActive: [UUID]) {
        saved = Set(currentActive).subtracting(previous)
        deleted = Set(previousActive).subtracting(currentActive)
    }
}
