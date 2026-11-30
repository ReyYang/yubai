import Foundation
import YubaiCore

/// The open ledger's category icons, worked out once whenever its categories change.
public enum CategoryIcons {
    public nonisolated(unsafe) private(set) static var current: [DS.Icon.CategoryKey: DS.Icon] = [:]
    nonisolated(unsafe) private static var source: [YubaiCore.Category] = []

    @MainActor public static func configure(_ categories: [YubaiCore.Category]) {
        guard categories != source else { return }
        source = categories
        current = DS.Icon.categoryIcons(categories)
    }
}
