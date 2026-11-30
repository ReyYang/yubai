import SwiftUI

public struct DSAccordion: View {
    public struct Item: Identifiable {
        public let id: String
        public let icon: DS.Icon
        public let title: String
        public let subitems: [String]
        public init(id: String, icon: DS.Icon, title: String, subitems: [String]) {
            self.id = id
            self.icon = icon
            self.title = title
            self.subitems = subitems
        }
    }
    public let items: [Item]
    @Binding public var expandedID: String?
    public var onSelect: (String, String) -> Void = { _, _ in }
    var onAdd: (String) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var enabled
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    public var body: some View {
        VStack(spacing: DS.Space.s4) {
            ForEach(items) { item in
                let expanded = expandedID == item.id
                VStack(spacing: 0) {
                    Button { expandedID = expanded ? nil : item.id } label: {
                        HStack(spacing: DS.Space.s12) {
                            DSIconView(icon: item.icon, size: DS.Size.icon,
                                       color: expanded ? DS.Color.accentInk : DS.Color.ink2)
                                .frame(width: DS.Size.iconTile, height: DS.Size.iconTile)
                                .dsSurface(expanded ? DS.Color.accentSoft : DS.Color.surface, radius: DS.Radius.s)
                            Text(item.title).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink).dsFillWidth()
                            Text("\(item.subitems.count) 个小类").dsText(DS.Font.tPill).foregroundStyle(DS.Color.ink3)
                            DSIconView(icon: .chevron, size: DS.Font.tPill.size,
                                       color: expanded ? DS.Color.ink : DS.Color.chevron)
                                .rotationEffect(.radians(expanded ? .pi / 2 : 0))
                                .animation(enabled ? DSMotion.animation(.chevronRotate, reduceMotion: reduceMotion) : nil, value: expanded)
                        }.padding(.horizontal, DS.Space.s12).frame(minHeight: DS.Size.rowCat)
                    }.dsPressStyle().accessibilityIdentifier("ds-accordion-\(item.id)")
                        .accessibilityValue(expanded ? "展开" : "收起")
                    if expanded {
                        VStack(spacing: 0) {
                            ForEach(item.subitems, id: \.self) { name in
                                Button { onSelect(item.id, name) } label: {
                                    Text(name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2)
                                        .dsFillWidth().frame(minHeight: DS.Size.rowSub)
                                        .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                                }.dsPressStyle()
                            }
                            Button { onAdd(item.id) } label: {
                                Label { Text("添加小类").dsText(DS.Font.tLabelStrong) } icon: {
                                    DSIconView(icon: .add, size: DS.Font.tLabelStrong.size)
                                }.foregroundStyle(DS.Color.accentInk).dsFillWidth().frame(minHeight: DS.Size.rowSub)
                                    .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                            }.dsPressStyle()
                        }.padding(.leading, DS.Space.s12 + DS.Size.iconTile + DS.Space.s12)
                            .padding(.trailing, DS.Space.s12).padding(.bottom, DS.Space.s8)
                            .transition(.opacity.animation(enabled ? DSMotion.animation(.accordion, reduceMotion: reduceMotion, property: .opacity) : nil))
                    }
                }.dsSurface(expanded ? DS.Color.raised : .clear, radius: DS.Radius.m)
                    .overlay(alignment: .top) {
                        if !expanded && item.id != items.first?.id {
                            DS.Color.separator.frame(height: DS.Stroke.hairline)
                                .padding(.leading, DS.Space.s12 + DS.Size.iconTile + DS.Space.s12)
                                .padding(.trailing, DS.Space.s12)
                        }
                    }
                    .animation(enabled ? DSMotion.animation(.accordion, reduceMotion: reduceMotion) : nil, value: expanded)
            }
        }.dsFillWidth()
    }
    public init(items: [Item], expandedID: Binding<String?>, onSelect: @escaping (String, String) -> Void = { _, _ in }, onAdd: @escaping (String) -> Void = { _ in }) {
        self.items = items
        self._expandedID = expandedID
        self.onSelect = onSelect
        self.onAdd = onAdd
    }
}
