import SwiftUI

public struct DSTabBar: View {
    public enum Tab: String { case home, overview }
    @Binding public var selection: Tab
    public var onEntry: () -> Void
    public var onEntryHold: () -> Void = {}
    @State private var held = false

    public var body: some View {
        HStack(spacing: DS.Space.s20) {
            tab(.home, title: "首页", icon: .tabHome)
            Button {
                // A long press already opened 常用; its release is not a tap.
                if held { held = false } else { onEntry() }
            } label: {
                HStack(spacing: HomeSpec.gap6) {
                    DSIconView(icon: .add, size: DS.Size.brandTile, color: DS.Color.onAccent)
                    Text("记一笔").dsText(DS.Font.tBody).fontWeight(.semibold)
                        .minimumScaleFactor(HomeSpec.numberMinimumScale)
                }.foregroundStyle(DS.Color.onAccent).lineLimit(1)
                    .padding(.horizontal, DS.Space.s20)
                    .frame(minWidth: HomeSpec.entryWidth, minHeight: DS.Size.ctaH).dsPill(DS.Color.accent)
            }.dsPressStyle().accessibilityIdentifier("addEntry")
                .simultaneousGesture(LongPressGesture(minimumDuration: DSInteraction.holdDuration).onEnded { _ in held = true; onEntryHold() })
                .accessibilityAction(named: "常用") { onEntryHold() }
            tab(.overview, title: "全景", icon: .tabOverview)
        }.dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(.horizontal, DS.Space.s12)
            .frame(maxWidth: .infinity, minHeight: HomeSpec.tabHeight)
            .background { DS.Color.bg.ignoresSafeArea(edges: .bottom) }
            .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
    }

    private func tab(_ tab: Tab, title: String, icon: DS.Icon) -> some View {
        Button { selection = tab } label: {
            VStack(spacing: HomeSpec.tabIconGap) {
                DSIconView(icon: icon, size: DS.Size.icon,
                           color: selection == tab ? DS.Color.accentInk : DS.Color.ink3)
                Text(title).dsText(DS.Font.tTab).fontWeight(selection == tab ? .semibold : .medium)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
            }.foregroundStyle(selection == tab ? DS.Color.accentInk : DS.Color.ink3)
                .frame(width: HomeSpec.tabWidth).frame(minHeight: DS.Size.ctaH)
        }.dsPressStyle().accessibilityAddTraits(selection == tab ? .isSelected : [])
            .accessibilityIdentifier(tab == .home ? "tab_ledger" : "tab_insights")
    }
    public init(selection: Binding<Tab>, onEntry: @escaping () -> Void, onEntryHold: @escaping () -> Void = {}) {
        self._selection = selection
        self.onEntry = onEntry
        self.onEntryHold = onEntryHold
    }
}
