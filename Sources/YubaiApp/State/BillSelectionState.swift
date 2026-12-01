import Foundation
import Observation

/// 首页多选：是否在挑账、挑了哪几笔。只由首页的行、底栏和 AppStore 的多选动作改。
/// 单独一块，勾一笔只让勾框、行底色和底栏重算，不重算整页。
@MainActor @Observable final class BillSelectionState {
    /// For previews and fixtures with no store: never picking.
    static let inert = BillSelectionState()

    private(set) var active = false
    private(set) var ids: Set<UUID> = []

    func begin(with id: UUID) {
        ids = [id]
        active = true
    }

    func toggle(_ id: UUID) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
    }

    /// A drag along the check column: the rows it covers take one state, the rest go back to how they were.
    func replace(with next: Set<UUID>) {
        if next != ids { ids = next }
    }

    func end() {
        guard active else { return }
        active = false
        ids = []
    }
}
