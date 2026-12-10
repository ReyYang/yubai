import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// The shared two-step picker. The caller commits additions and assignments in
/// its own transaction, so quick sorting retains one save and one undo.
struct CategoryPicker: View {
    enum Style { case grid, sections, entry }
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.surfacePresentations) private var presentations
    @Environment(\.surfaceNavigation) private var navigation
    let income: Bool
    var selected: CategoryAssignment? = nil
    var suggested: String? = nil
    var applyingCount = 0
    var identifier = "categoryPicker"
    var style = Style.grid
    var addInline: ((String?) -> Void)? = nil
    let choose: (CategoryAssignment, CategoryAddition?) -> Bool
    @State private var expanded: String?

    private var categories: [YubaiCore.Category] {
        let ordered = store.ledger.current.orderedCategories(income: income)
        if style != .grid { return ordered }
        return ordered.filter { $0.name == suggested } + ordered.filter { $0.name != suggested }
    }
    var body: some View {
        Group {
            switch style {
            case .sections: sections
            case .entry: entrySections
            case .grid: grid
            }
        }
        .onChange(of: income) { _, _ in expanded = nil }
        .onChange(of: store.ledger.current.id) { _, _ in expanded = nil }
    }
    private func add(parent: String?) {
        if let addInline { addInline(parent); return }
        // YHU-18: naming a category types text, so it is pushed on this surface's stack where there is one.
        if navigation.available {
            navigation.push {
                CategoryAdditionSheet(income: income, parent: parent, applyingCount: applyingCount) { addition in
                    choose(addition.assignment, addition)
                }.pushedForm()
            }
            return
        }
        presentations.presentSheet {
            NavigationStack {
                CategoryAdditionSheet(income: income, parent: parent, applyingCount: applyingCount) { addition in
                    choose(addition.assignment, addition)
                }
            }.environment(store).appErrors().yubaiSheetBackground()
        }
    }
    private var grid: some View {
        CategoryGridLayout {
            ForEach(categories) { category in
                mainTile(category)
                    .layoutValue(key: CategoryExpandedKey.self, value: expanded == category.name)
            }
            addButton
            if let category = categories.first(where: { $0.name == expanded }) {
                smallItems(category).layoutValue(key: CategoryPanelKey.self, value: true)
            }
        }
    }
    /// Entry forms show both levels together: a main button confirms main-only,
    /// while a small-item button confirms the complete assignment immediately.
    private var sections: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space16) {
            ForEach(categories) { category in
                VStack(alignment: .leading, spacing: YubaiSpace.space8) {
                    CategoryChoiceChip(title: category.name, selected: selected?.category == category.name,
                                       outlined: suggested == category.name && selected?.category != category.name, prominent: true) {
                        _ = choose(.init(category: category.name), nil)
                    }.accessibilityIdentifier(identifier + "Category_" + category.name)
                        .accessibilityHint("只记" + category.name)
                    if !category.subcategories.isEmpty {
                        ChipFlow {
                            ForEach(category.subcategories, id: \.self) { sub in
                                CategoryChoiceChip(title: sub, selected: selected == .init(category: category.name, subcategory: sub)) {
                                    _ = choose(.init(category: category.name, subcategory: sub), nil)
                                }.accessibilityIdentifier(identifier + "Subcategory_" + category.name + "/" + sub)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            addButton
        }
    }
    /// 记一笔的「选分类」：常用在上，全部在下；选中的大类若有小项，小项列在下面。
    private var entrySections: some View {
        let frequent = Array(categories.prefix(4))
        let rest = Array(categories.dropFirst(4))
        return VStack(alignment: .leading, spacing: YubaiSpace.space20) {
            entryGroup("常用", frequent)
            if !rest.isEmpty { entryGroup("全部", rest) }
            if let main = categories.first(where: { $0.name == selected?.category }), !main.subcategories.isEmpty {
                entrySubcategories(main)
            }
            Button { add(parent: nil) } label: {
                Label("新分类", icon: .add, size: YubaiFont.callout.size).yubaiFont(YubaiFont.callout, weight: .medium)
                    .foregroundStyle(YubaiColor.brandInk).frame(minHeight: YubaiSize.tapMin).contentShape(Rectangle())
            }.buttonStyle(PressButtonStyle()).accessibilityIdentifier(identifier + "Add")
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func entryGroup(_ title: String, _ list: [YubaiCore.Category]) -> some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space4) {
            Text(title).yubaiFont(YubaiFont.caption, weight: .semibold).foregroundStyle(YubaiColor.labelSecondary)
                .padding(.horizontal, YubaiSpace.space4)
            ChipFlow {
                ForEach(list) { category in
                    CategoryChoiceChip(title: category.name, selected: selected?.category == category.name,
                                       outlined: suggested == category.name && selected?.category != category.name) {
                        _ = choose(.init(category: category.name), nil)
                    }.accessibilityIdentifier(identifier + "Category_" + category.name)
                }
            }
        }
    }
    private func entrySubcategories(_ main: YubaiCore.Category) -> some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space4) {
            Text(main.name).yubaiFont(YubaiFont.caption, weight: .semibold).foregroundStyle(YubaiColor.labelSecondary)
                .padding(.horizontal, YubaiSpace.space4)
            ChipFlow {
                ForEach(main.subcategories, id: \.self) { sub in
                    CategoryChoiceChip(title: sub, selected: selected == .init(category: main.name, subcategory: sub)) {
                        _ = choose(.init(category: main.name, subcategory: sub), nil)
                    }.accessibilityIdentifier(identifier + "Subcategory_" + main.name + "/" + sub)
                }
            }
        }
    }
    private var addButton: some View {
        Button { add(parent: expanded) } label: {
            Label("加一个", icon: .add, size: YubaiFont.button.size).yubaiFont(YubaiFont.button)
                .lineLimit(1).fixedSize().padding(.horizontal, YubaiSpace.gapGroup)
                .frame(maxWidth: .infinity, minHeight: YubaiSize.rowSingle)
                .foregroundStyle(YubaiColor.brandInk)
                .overlay { Capsule().strokeBorder(YubaiColor.grabber, lineWidth: YubaiSize.separator) }
                .contentShape(Capsule())
        }.buttonStyle(PressButtonStyle()).accessibilityIdentifier(identifier + "Add")
    }
    private func mainTile(_ category: YubaiCore.Category) -> some View {
        let active = expanded == category.name || (expanded == nil && selected?.category == category.name)
        return Button {
            if category.subcategories.isEmpty { _ = choose(.init(category: category.name), nil) }
            else { withAnimation(DSMotion.animation(.accordion, reduceMotion: reduceMotion)) { expanded = expanded == category.name ? nil : category.name } }
        } label: {
            Text(category.name).yubaiFont(YubaiFont.button, weight: active || suggested == category.name ? .semibold : .regular)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, YubaiSpace.gapGroup)
                .frame(maxWidth: .infinity, minHeight: YubaiSize.rowSingle)
                .foregroundStyle(active ? YubaiColor.onBrand : (suggested == category.name ? YubaiColor.brandInk : YubaiColor.label))
                .background(active ? YubaiColor.brand : YubaiColor.raised, in: Capsule())
                .overlay { if !active && suggested == category.name { Capsule().strokeBorder(YubaiColor.brand, lineWidth: YubaiSize.lineWidth) } }
                .contentShape(Capsule())
        }.buttonStyle(PressButtonStyle()).opacity(expanded != nil && expanded != category.name ? 0.45 : 1)
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityValue(expanded == category.name ? "已展开" : "")
            .accessibilityHint(category.subcategories.isEmpty ? "选择这个分类" : "展开或收起小项")
            .accessibilityIdentifier(identifier + "Category_" + category.name)
    }
    private func smallItems(_ category: YubaiCore.Category) -> some View {
        ChipFlow {
            ForEach(category.subcategories, id: \.self) { sub in
                CategoryChoiceChip(title: sub, selected: selected == .init(category: category.name, subcategory: sub)) {
                    if choose(.init(category: category.name, subcategory: sub), nil) { expanded = nil }
                }.accessibilityIdentifier(identifier + "Subcategory_" + category.name + "/" + sub)
            }
            CategoryChoiceChip(title: "只记" + category.name, outlined: true) {
                if choose(.init(category: category.name), nil) { expanded = nil }
            }.accessibilityIdentifier(identifier + "MainOnly_" + category.name)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(YubaiSpace.gapGroup)
            .paperCardSurface(in: RoundedRectangle(cornerRadius: YubaiRadius.card, style: .continuous))
    }
}

/// Value-based form control; uses the same picker without auto-applying a draft.
struct CategoryPickerField: View {
    @Environment(AppStore.self) private var store
    @Environment(\.surfacePresentations) private var presentations
    let income: Bool
    let selection: CategoryAssignment
    var suggested: String? = nil
    var allowsDirectionChange = false
    var identifier = "categoryField"
    var directionChanged: (Bool) -> Void = { _ in }
    let choose: (CategoryAssignment) -> Void
    var body: some View {
        Button {
            presentations.presentSheet {
                CategoryFieldSheet(income: income, selection: selection, suggested: suggested,
                                   allowsDirectionChange: allowsDirectionChange, identifier: identifier,
                                   directionChanged: directionChanged, choose: choose)
                    .environment(store).appErrors().yubaiSheetBackground()
            }
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack { Text("分类").fixedSize(); Spacer(); value }
                VStack(alignment: .leading, spacing: YubaiSpace.space8) { Text("分类").fixedSize(); value }
            }.yubaiFont(YubaiFont.row).foregroundStyle(YubaiColor.label)
                .frame(minHeight: YubaiSize.tapMin).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(identifier)
    }
    private var value: some View {
        HStack(spacing: YubaiSpace.space8) {
            Text(Classification.displayCategory(selection.category) + (selection.subcategory.map { " · " + $0 } ?? "")).lineLimit(1).fixedSize()
            DSIconView(icon: .chevron, size: YubaiFont.caption.size)
        }.foregroundStyle(YubaiColor.brandInk)
    }
}

private struct CategoryFieldSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsDrawerDismiss) private var drawerDismiss
    let income: Bool
    let selection: CategoryAssignment
    let suggested: String?
    let allowsDirectionChange: Bool
    let identifier: String
    let directionChanged: (Bool) -> Void
    let choose: (CategoryAssignment) -> Void
    @State private var direction: Bool
    init(income: Bool, selection: CategoryAssignment, suggested: String?, allowsDirectionChange: Bool,
         identifier: String, directionChanged: @escaping (Bool) -> Void, choose: @escaping (CategoryAssignment) -> Void) {
        self.income = income; self.selection = selection; self.suggested = suggested
        self.allowsDirectionChange = allowsDirectionChange; self.identifier = identifier
        self.directionChanged = directionChanged; self.choose = choose
        _direction = State(initialValue: income)
    }
    private func closeSheet() { if let drawerDismiss { drawerDismiss() } else { dismiss() } }
    var body: some View {
        NavigationStack {
            Page(topPadding: YubaiSpace.space8) {
                if allowsDirectionChange {
                    Picker("收支", selection: $direction) { Text("支出").tag(false); Text("收入").tag(true) }.pickerStyle(.segmented)
                }
                CategoryPicker(income: direction, selected: direction == income ? selection : nil,
                               suggested: direction == income ? suggested : nil, identifier: identifier) { choice, addition in
                    if let addition, !store.update("添加分类", { try addition.apply(to: &$0) }) { return false }
                    directionChanged(direction); choose(choice); closeSheet(); return true
                }
            }.manualSheetHeader("分类", showsAction: false, cancel: { closeSheet() })
        }
    }
}

struct CategoryAdditionSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsDrawerDismiss) private var drawerDismiss
    let income: Bool
    @State var parent: String?
    var applyingCount = 0
    let add: (CategoryAddition) -> Bool
    private let initialParent: String?
    @State private var name = ""
    @State private var allParents = false
    private let inlineCancel: (() -> Void)?
    init(income: Bool, parent: String?, applyingCount: Int = 0, cancel: (() -> Void)? = nil, add: @escaping (CategoryAddition) -> Bool) {
        self.income = income; _parent = State(initialValue: parent); initialParent = parent
        self.applyingCount = applyingCount; self.add = add
        inlineCancel = cancel
    }
    private func closeSheet() {
        if let inlineCancel { inlineCancel() }
        else if let drawerDismiss { drawerDismiss() }
        else { dismiss() }
    }
    private var addition: CategoryAddition { .init(name: name, parent: parent, income: income) }
    private var validationError: String? {
        var ledger = store.ledger.current
        do { try addition.apply(to: &ledger); return nil } catch { return error.localizedDescription }
    }
    private var valid: Bool { validationError == nil }
    private var parents: [YubaiCore.Category] {
        let ordered = store.ledger.current.orderedCategories(income: income).filter { !$0.isCatchAll }
        return ordered.filter { $0.name == initialParent } + ordered.filter { $0.name != initialParent }
    }
    var body: some View {
        Page(spacing: YubaiSpace.space24, topPadding: YubaiSpace.space8) {
            Card(style: .list) {
                CardTextFieldRow(title: "名字", text: $name, identifier: "categoryAdditionName", autofocus: true, error: name.isEmpty ? nil : validationError)
            }
            VStack(alignment: .leading, spacing: YubaiSpace.space8) {
                Text("放在").yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary)
                ChipFlow {
                    CategoryChoiceChip(title: "新的大类", selected: parent == nil) { parent = nil }
                        .accessibilityIdentifier("categoryAdditionMain")
                    ForEach(allParents ? parents : Array(parents.prefix(3))) { category in
                        CategoryChoiceChip(title: category.name, selected: parent == category.name) { parent = category.name }
                            .accessibilityIdentifier("categoryAdditionParent_" + category.name)
                    }
                    if !allParents && parents.count > 3 {
                        CategoryChoiceChip(title: "更多…", outlined: true) { allParents = true }
                    }
                }
            }
        }.manualSheetHeader("加一个", actionTitle: "加上", enabled: valid, actionIdentifier: "categoryAdditionSave", cancel: {
            closeSheet()
        }, action: {
            if add(addition) { closeSheet() }
        })
    }
}

private struct CategoryExpandedKey: LayoutValueKey { static let defaultValue = false }
private struct CategoryPanelKey: LayoutValueKey { static let defaultValue = false }

/// Three columns at ordinary sizes; wider labels wrap as intact tiles. The small
/// item panel spans the available width directly after the expanded tile's row.
private struct CategoryGridLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? 350, subviews: subviews).0
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(width: bounds.width, subviews: subviews).1
        for i in subviews.indices {
            let frame = frames[i]
            subviews[i].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                              proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
    private func arrange(width: CGFloat, subviews: Subviews) -> (CGSize, [CGRect]) {
        let gap = YubaiSpace.space8
        let base = max(0, (width - gap * 2) / 3)
        let panel = subviews.indices.first { subviews[$0][CategoryPanelKey.self] }
        var frames = Array(repeating: CGRect.zero, count: subviews.count)
        var row: [Int] = []; var rowWidth: CGFloat = .zero; var rowHeight: CGFloat = .zero; var y: CGFloat = .zero
        func flush() {
            guard !row.isEmpty else { return }
            y += rowHeight + gap
            if row.contains(where: { subviews[$0][CategoryExpandedKey.self] }), let panel {
                let size = subviews[panel].sizeThatFits(ProposedViewSize(width: width, height: nil))
                frames[panel] = CGRect(x: YubaiSpace.none, y: y, width: width, height: size.height); y += size.height + gap
            }
            row = []; rowWidth = 0; rowHeight = 0
        }
        for i in subviews.indices where i != panel {
            let ideal = subviews[i].sizeThatFits(.unspecified)
            let tileWidth = min(width, max(base, ideal.width))
            let size = subviews[i].sizeThatFits(ProposedViewSize(width: tileWidth, height: nil))
            if !row.isEmpty && (row.count == 3 || rowWidth + gap + tileWidth > width + 0.5) { flush() }
            let x = row.isEmpty ? 0 : rowWidth + gap
            frames[i] = CGRect(x: x, y: y, width: tileWidth, height: size.height)
            row.append(i); rowWidth = x + tileWidth; rowHeight = max(rowHeight, size.height)
        }
        flush()
        return (CGSize(width: width, height: max(0, y - gap)), frames)
    }
}
