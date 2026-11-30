import SwiftUI
import YubaiCore

public struct DSCategoryPicker: View {
    public struct Category: Identifiable {
        public let id: String
        public let name: String
        public let icon: DS.Icon
        public var suggested = false
        public init(id: String, name: String, icon: DS.Icon, suggested: Bool = false) {
            self.id = id
            self.name = name
            self.icon = icon
            self.suggested = suggested
        }
    }
    public let categories: [Category]
    public let subcategories: [String]
    @Binding public var selectedID: String
    @Binding public var selectedSubcategory: String?
    var onAll: () -> Void = {}
    var onAdd: () -> Void = {}
    public var body: some View {
        VStack(spacing: DS.Space.s16) {
            HStack(alignment: .top, spacing: DS.Space.s8) {
                ForEach(categories.prefix(DSLayout.categoryRow)) { category in
                    let selected = category.id == selectedID
                    Button {
                        if category.id == categories.last?.id { onAll() }
                        else { selectedID = category.id; selectedSubcategory = nil }
                    } label: {
                        VStack(spacing: DS.Space.s4) {
                            DSIconView(icon: category.icon, size: EntrySpec.categoryIcon,
                                       color: selected ? DS.Color.accentInk : DS.Color.ink2)
                                .frame(width: DS.Size.catCircle, height: DS.Size.catCircle)
                                .dsPill(selected ? DS.Color.accentSoft : DS.Color.surface)
                                .overlay(alignment: .topTrailing) {
                                    if category.suggested && !selected {
                                        Circle().fill(DS.Color.accent).frame(width: DS.Space.s8, height: DS.Space.s8)
                                            .padding(EntrySpec.guessRing)
                                            .background(DS.Color.bg, in: Circle())
                                            .padding(max(0, EntrySpec.guessInset - EntrySpec.guessRing))
                                    }
                                }
                            Text(category.name).dsText(DS.Font.tCaption).fontWeight(selected ? .semibold : .regular)
                                .foregroundStyle(selected ? DS.Color.ink : DS.Color.ink2)
                        }.frame(maxWidth: .infinity)
                    }.dsPressStyle().accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: DS.Space.s8) {
                    ForEach(subcategories, id: \.self) { name in
                        let selected = selectedSubcategory == name
                        Button { selectedSubcategory = name } label: {
                            Text(name).dsText(DS.Font.tPill).fontWeight(selected ? .semibold : .regular)
                                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(selected ? DS.Color.accentInk : DS.Color.ink2)
                                .padding(.horizontal, DS.Space.s12).frame(minHeight: DS.Size.chipH)
                                .dsPill(selected ? DS.Color.accentSoft : DS.Color.surface)
                        }.dsPressStyle().accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Button(action: onAdd) {
                        DSIconView(icon: .add, size: DS.Font.tCaption.size, color: DS.Color.ink2)
                            .frame(width: DS.Size.chipH, height: DS.Size.chipH).dsPill()
                    }.dsPressStyle().accessibilityLabel("添加小类")
                }
            }.scrollIndicators(.hidden)
        }.dsFillWidth()
    }
    public init(categories: [Category], subcategories: [String], selectedID: Binding<String>, selectedSubcategory: Binding<String?>, onAll: @escaping () -> Void = {}, onAdd: @escaping () -> Void = {}) {
        self.categories = categories
        self.subcategories = subcategories
        self._selectedID = selectedID
        self._selectedSubcategory = selectedSubcategory
        self.onAll = onAll
        self.onAdd = onAdd
    }
}
