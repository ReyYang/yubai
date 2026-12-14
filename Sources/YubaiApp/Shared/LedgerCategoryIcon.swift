import SwiftUI
import YubaiDesignSystem

/// A row icon describes its category; an unknown category is a neutral dot.
struct LedgerCategoryIcon: View {
    @Environment(AppStore.self) private var store
    let category: String
    var pending = false
    var income: Bool? = nil
    private var icon: DS.Icon {
        let name = category.components(separatedBy: " · ").first ?? category
        let match = store.ledger.current.categories.first { $0.name == name && (income == nil || $0.income == income) }
        return match.map(\.entryIcon) ?? .catOther
    }
    var body: some View {
        Group {
            if pending { Circle().fill(YubaiColor.labelSecondary).frame(width: 6, height: 6) }
            else {
                DSIconView(icon: icon, size: YubaiFont.callout.size, color: YubaiColor.labelMuted)
            }
        }.accessibilityHidden(true)
    }
}
