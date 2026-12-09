import SwiftUI
import YubaiCore
import YubaiDesignSystem

private struct CategoryDetailRoute: Identifiable, Hashable { let name: String; let income: Bool; var id: String { CategoryNamespace.key(name, income: income) } }
private struct CategorySmallItem: Identifiable { let name: String; var id: String { name } }

struct CategoriesView: View {
    @Environment(AppStore.self) private var store
    @State private var income = false
    @State private var sorting = false
    @State private var adding = false
    @State private var detail: CategoryDetailRoute?
    private var categories: [YubaiCore.Category] { store.ledger.current.orderedCategories(income: income) }
    private var hidden: [YubaiCore.Category] { store.ledger.current.orderedCategories(income: income, hidden: true) }
    private var cycleCounts: [String: Int] {
        let ledger = store.ledger.current
        let start = store.ledger.funds.cycleStart
        var counts: [String: Int] = [:]
        for entry in store.ledger.sortedEntries {
            if entry.date < start { break }
            guard entry.deletedAt == nil, entry.date <= store.ledger.financialNow, entry.nature.categoryIncome == income else { continue }
            counts[ledger.normalizedCategory(for: entry).category, default: 0] += 1
        }
        return counts
    }
    var body: some View {
        VStack(spacing: YubaiSpace.space12) {
            DSSegmented(choices: [(false, "支出"), (true, "收入")], selection: $income, width: nil,
                          identifier: { $0 ? "categoriesDirection_income" : "categoriesDirection_expense" })
                .padding(.horizontal, YubaiSpace.insetPage).padding(.top, YubaiSpace.space8)
                .accessibilityElement(children: .contain).accessibilityIdentifier("categoriesDirection")
            if sorting { ordering }
            else {
                let counts = cycleCounts
                let used = categories.filter { (counts[$0.name] ?? 0) > 0 }.sorted { (counts[$0.name] ?? 0) > (counts[$1.name] ?? 0) }
                let unused = categories.filter { (counts[$0.name] ?? 0) == 0 }
                Page(spacing: YubaiSpace.space12, topPadding: YubaiSpace.none) {
                    if !used.isEmpty { categoryRows(used, counts: counts) }
                    if !unused.isEmpty {
                        Text("这个周期没用到的").yubaiFont(YubaiFont.callout, weight: .semibold).foregroundStyle(YubaiColor.labelSecondary)
                            .padding(.horizontal, YubaiSpace.space4).padding(.top, YubaiSpace.space8)
                        categoryRows(unused, counts: counts)
                    }
                    if !hidden.isEmpty {
                        NavigationLink { HiddenCategoriesView(income: income) } label: {
                            Card(style: .list) {
                                HStack {
                                    Text("已隐藏 · \(hidden.count)").yubaiFont(YubaiFont.callout).lineLimit(1).fixedSize()
                                    Spacer(); categoryChevron
                                }.foregroundStyle(YubaiColor.labelSecondary).frame(minHeight: YubaiSize.tapMin)
                            }
                        }.hidesListDisclosure().buttonStyle(PressButtonStyle()).accessibilityIdentifier("hiddenCategories")
                    }
                }
            }
        }.paperBackground().foregroundStyle(YubaiColor.label).navigationTitle(sorting ? "排序" : "分类").yubaiNavigation()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { sorting.toggle() } label: {
                        Text(sorting ? "完成" : "排序").fixedSize(horizontal: true, vertical: false)
                    }.accessibilityIdentifier("sortCategories")
                }
                if !sorting {
                    ToolbarItem(placement: .primaryAction) {
                        Button { adding = true } label: {
                            Text("新分类").fixedSize(horizontal: true, vertical: false)
                        }.accessibilityIdentifier("addMainCategory")
                    }
                }
            }
            .navigationDestination(item: $detail) { route in CategoryDetailView(originalName: route.name, income: route.income) }
            .dsDrawerSheet(isPresented: $adding, style: .tall) {
                NavigationStack {
                    CategoryNameSheet(title: "加一个大类", income: income) { name in
                        guard store.update("添加分类", { try CategoryModel.add(YubaiCore.Category(name, income: income), in: &$0) }) else { return false }
                        detail = .init(name: name, income: income); return true
                    }
                }.environment(store).appErrors().yubaiSheetBackground()
            }
    }
    private func categoryRows(_ rows: [YubaiCore.Category], counts: [String: Int]) -> some View {
        CardRows(rows, hasLeadingIcon: true) { category in
            if category.isCatchAll {
                HStack(spacing: YubaiSpace.gapGroup) { iconTile(category.name); categoryName(category.name); Spacer(minLength: YubaiSpace.none) }
                    .frame(minHeight: YubaiSize.rowDouble)
            } else {
                Button { detail = .init(name: category.name, income: income) } label: {
                    HStack(spacing: YubaiSpace.gapGroup) {
                        iconTile(category.name)
                        categoryName(category.name)
                        Spacer(minLength: YubaiSpace.space8)
                        if let count = counts[category.name], count > 0 {
                            Text("\(count.formatted()) 笔").yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary)
                        }
                    }.frame(minHeight: YubaiSize.rowDouble).contentShape(Rectangle())
                }.buttonStyle(PressButtonStyle()).accessibilityIdentifier("manageCategory_" + category.name)
            }
        }
    }
    private func iconTile(_ name: String) -> some View {
        LedgerCategoryIcon(category: name, income: income)
            .frame(width: YubaiSize.rowIcon, height: YubaiSize.rowIcon)
            .background(YubaiColor.iconTile, in: RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous)).accessibilityHidden(true)
    }
    private var ordering: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space12) {
            List {
                ForEach(Array(categories.filter { !$0.isCatchAll }.enumerated()), id: \.element.id) { index, category in
                    HStack(spacing: YubaiSpace.gapGroup) {
                        Text("\(index + 1)").yubaiFont(YubaiFont.amountSmall)
                            .foregroundStyle(YubaiColor.labelSecondary)
                            .frame(minWidth: YubaiSpace.space16).fixedSize()
                        categoryName(category.name)
                    }.frame(minHeight: YubaiSize.tapMin).listRowBackground(YubaiColor.paperSheet)
                        .accessibilityIdentifier("categoryOrder_" + category.name)
                }.onMove(perform: move)
                ForEach(categories.filter { $0.isCatchAll }) { category in
                    categoryName(category.name).frame(minHeight: YubaiSize.tapMin).listRowBackground(YubaiColor.paperSheet)
                }
            }.listStyle(.plain).scrollContentBackground(.hidden)
                .clipShape(RoundedRectangle(cornerRadius: YubaiRadius.card, style: .continuous)).padding(.horizontal, YubaiSpace.insetPage)
                #if os(iOS)
                .environment(\.editMode, .constant(.active))
                #endif
            VStack(alignment: .leading, spacing: YubaiSpace.space8) {
                Text("记一笔先显示").yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary)
                ChipFlow {
                    ForEach(Array(categories.prefix(5))) { category in
                        Text(category.name).accessibilityIdentifier("truncatableName").yubaiFont(YubaiFont.callout).lineLimit(1).fixedSize()
                            .padding(.horizontal, YubaiSpace.gapGroup).padding(.vertical, YubaiSpace.space8)
                            .background(YubaiColor.card, in: Capsule())
                    }
                }.accessibilityIdentifier("categoryOrderPreview")
            }.padding(.horizontal, YubaiSpace.insetPage).padding(.bottom, YubaiSpace.insetPage)
        }
    }
    private func move(from offsets: IndexSet, to destination: Int) {
        var names = categories.filter { !$0.isCatchAll }.map(\.name)
        names.move(fromOffsets: offsets, toOffset: destination)
        if let other = categories.first(where: { $0.isCatchAll }) { names.append(other.name) }
        let allowed = Set(store.ledger.current.categories.filter { !$0.system && $0.income == income }.map(\.name))
        var seen = Set(names)
        let remaining = (store.ledger.current.categoryOrder(income: income) + store.ledger.current.categories.filter { $0.income == income }.map(\.name))
            .filter { allowed.contains($0) && seen.insert($0).inserted }
        store.update("分类排序", recordUndo: false) { try CategoryModel.setOrder(names + remaining, income: income, in: &$0) }
    }

}

private struct CategoryDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let originalName: String
    let income: Bool
    @State private var name = ""
    @State private var savedName = ""
    @FocusState private var nameFocused: Bool
    @State private var smallItem: CategorySmallItem?
    @State private var adding = false
    @State private var merging = false
    @State private var removing = false
    private var categoryName: String { store.ledger.current.categoryAssignment(category: originalName, income: income).category }
    private var category: YubaiCore.Category? { store.ledger.current.categories.first { $0.name == categoryName && $0.income == income } }
    private var nameError: String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean != categoryName, !savedName.isEmpty else { return nil }
        var ledger = store.ledger.current
        do { try CategoryModel.rename(categoryName, to: clean, income: income, in: &ledger); return nil } catch { return error.localizedDescription }
    }
    var body: some View {
        Page(spacing: YubaiSpace.space24, topPadding: YubaiSpace.space8) {
            if let category {
                Card(style: .list) {
                    VStack(spacing: YubaiSpace.none) {
                        CardTextFieldRow(title: "名字", text: $name, identifier: "categoryName", focus: $nameFocused, error: nameError, submit: rename)
                        categorySeparator
                        recordedCount(categoryName, income: income, ledger: store.ledger.current)
                    }
                }
                VStack(alignment: .leading, spacing: YubaiSpace.space8) {
                    Text("小项").yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary)
                    ChipFlow {
                        ForEach(category.subcategories, id: \.self) { sub in
                            CategoryChoiceChip(title: sub) { nameFocused = false; rename(); smallItem = .init(name: sub) }
                                .accessibilityIdentifier("editSubcategory_" + sub)
                        }
                        CategoryChoiceChip(title: "加小项", outlined: true) { nameFocused = false; rename(); adding = true }
                            .accessibilityIdentifier("addSubcategory")
                    }
                }
                Card(style: .list) {
                    VStack(spacing: YubaiSpace.none) {
                        Button { nameFocused = false; rename(); merging = true } label: {
                            HStack { Text("合并到…").lineLimit(1).fixedSize(); Spacer(); categoryChevron }
                                .yubaiFont(YubaiFont.row).frame(minHeight: YubaiSize.rowSingle).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("mergeCategory")
                        categorySeparator
                        Toggle(isOn: Binding(get: { category.hidden }, set: { hidden in
                            store.update("修改分类") { try CategoryModel.setHidden(hidden, category: categoryName, income: income, in: &$0) }
                        })) { Text("记账时藏起来").lineLimit(1).fixedSize() }
                            .yubaiFont(YubaiFont.row).tint(YubaiColor.toggleOn).frame(minHeight: YubaiSize.rowSingle)
                            .accessibilityIdentifier("hideCategory")
                    }
                }
                Button("删掉") { nameFocused = false; removing = true }.buttonStyle(DestructiveButtonStyle())
                    .accessibilityIdentifier("deleteMainCategory")

            }
        }.navigationTitle(categoryName).yubaiNavigation()
            .onAppear { name = categoryName; savedName = categoryName }
            .onChange(of: nameFocused) { _, focused in if !focused { rename() } }
            .onDisappear { rename() }
            .dsDrawerSheet(item: $smallItem, style: .tall) { item in
                NavigationStack { CategorySubcategoryEditor(category: categoryName, income: income, original: item.name) }
                    .environment(store).appErrors().yubaiSheetBackground()
            }
            .dsDrawerSheet(isPresented: $adding, style: .tall) {
                NavigationStack {
                    CategoryNameSheet(title: "加小项", income: income, parent: categoryName) { name in
                        store.update("添加小项") { try CategoryModel.addSubcategory(name, to: categoryName, income: income, in: &$0) }
                    }
                }.environment(store).appErrors().yubaiSheetBackground()
            }
            .dsDrawerSheet(isPresented: $merging, style: .tall) {
                NavigationStack { CategoryMergeView(source: categoryName, income: income) { dismiss() } }
                    .environment(store).appErrors().yubaiSheetBackground()
            }
            .dsDrawerSheet(isPresented: $removing, style: .tall) {
                NavigationStack { CategoryMergeView(source: categoryName, income: income, removing: true) { dismiss() } }
                    .environment(store).appErrors().yubaiSheetBackground()
            }
    }
    private func rename() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard category != nil, categoryName == savedName, clean != categoryName, nameError == nil else { return }
        if store.update("修改分类", { try CategoryModel.rename(categoryName, to: clean, income: income, in: &$0) }) { name = clean; savedName = clean }
        else { name = categoryName }
    }
}

private struct CategoryNameSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsDrawerDismiss) private var drawerDismiss
    let title: String
    let income: Bool
    var parent: String? = nil
    let save: (String) -> Bool
    @State private var name = ""
    private var validationError: String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return "填写名字" }
        if clean.count > 200 || clean.contains("/") || clean == "其他" || Classification.isPending(clean) { return "分类名称无效" }
        var ledger = store.ledger.current
        do {
            if let parent { try CategoryModel.addSubcategory(clean, to: parent, income: income, in: &ledger) }
            else { try CategoryModel.add(YubaiCore.Category(clean, income: income), in: &ledger) }
            return nil
        } catch { return error.localizedDescription }
    }
    var body: some View {
        Page(topPadding: YubaiSpace.space8) {
            Card(style: .list) {
                CardTextFieldRow(title: "名字", text: $name, identifier: "newCategoryName", autofocus: true,
                                 error: name.isEmpty ? nil : validationError)
            }
        }.manualSheetHeader(title, actionTitle: "加上", enabled: validationError == nil,
                             actionIdentifier: "saveNewCategory", action: {
            if save(name.trimmingCharacters(in: .whitespacesAndNewlines)) { if let drawerDismiss { drawerDismiss() } else { dismiss() } }
        })
    }
}

private struct CategorySubcategoryEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsDrawerDismiss) private var drawerDismiss
    let category: String
    let income: Bool
    let original: String
    @State private var name = ""
    private func closeSheet() { if let drawerDismiss { drawerDismiss() } else { dismiss() } }
    private var validationError: String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean == original { return nil }
        var ledger = store.ledger.current
        do { try CategoryModel.renameSubcategory(original, in: category, to: clean, income: income, ledger: &ledger); return nil }
        catch { return error.localizedDescription }
    }
    var body: some View {
        Page(spacing: YubaiSpace.space16, topPadding: YubaiSpace.space8) {
            Card(style: .list) {
                VStack(spacing: YubaiSpace.none) {
                    CardTextFieldRow(title: "名字", text: $name, identifier: "subcategoryName", autofocus: true, error: validationError)
                    categorySeparator
                    recordedCount(category, subcategory: original, income: income, ledger: store.ledger.current)
                }
            }
            Button("删掉") {
                if store.update("删除小项", { try CategoryModel.removeSubcategory(original, from: category, income: income, in: &$0) }) { closeSheet() }
            }.buttonStyle(DestructiveButtonStyle())
                .accessibilityIdentifier("deleteSubcategory")
        }.onAppear { name = original }.manualSheetHeader("小项", enabled: validationError == nil,
                                               actionIdentifier: "saveSubcategory", action: {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean == original || store.update("修改小项", { try CategoryModel.renameSubcategory(original, in: category, to: clean, income: income, ledger: &$0) }) { closeSheet() }
        })
    }
}

private struct CategoryMergeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsDrawerDismiss) private var drawerDismiss
    let source: String
    let income: Bool
    var removing = false
    let merged: () -> Void
    @State private var target: String?
    var body: some View {
        Page(topPadding: YubaiSpace.space8) {
            CardRows(store.ledger.current.orderedCategories(income: income).filter { $0.name != source }) { category in
                Button { target = category.name } label: {
                    HStack {
                        categoryName(category.name); Spacer()
                        if target == category.name { DSIconView(icon: .done, size: YubaiFont.body.size, color: YubaiColor.brandInk) }
                    }.frame(minHeight: YubaiSize.tapMin).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(target == category.name ? .isSelected : [])
                    .accessibilityIdentifier("mergeInto_" + category.name)
            }
        }.manualSheetHeader(removing ? source + "挪到" : source + "合并到", actionTitle: removing ? "删掉" : "合并", enabled: target != nil, actionIdentifier: "confirmCategoryMerge", action: {
            guard let target else { return }
            if store.update(removing ? "删除分类" : "合并分类", { try CategoryModel.merge(source, into: target, income: income, in: &$0) }) {
                if let drawerDismiss { drawerDismiss() } else { dismiss() }
                merged()
            }
        })
    }
}

private struct HiddenCategoriesView: View {
    @Environment(AppStore.self) private var store
    let income: Bool
    var body: some View {
        Page(topPadding: YubaiSpace.space8) {
            CardRows(store.ledger.current.orderedCategories(income: income, hidden: true)) { category in
                HStack {
                    categoryName(category.name); Spacer()
                    Button("显示") { store.update("修改分类") { try CategoryModel.setHidden(false, category: category.name, income: income, in: &$0) } }
                        .yubaiFont(YubaiFont.callout).foregroundStyle(YubaiColor.brandInk).fixedSize()
                        .frame(minHeight: YubaiSize.tapMin).accessibilityIdentifier("unhideCategory_" + category.name)
                }
            }
        }.navigationTitle("已隐藏").yubaiNavigation()
    }
}

private func categoryName(_ name: String) -> some View { Text(name).accessibilityIdentifier("truncatableName").yubaiFont(YubaiFont.row).lineLimit(1).truncationMode(.tail) }
private var categoryChevron: some View { DSIconView(icon: .chevron, size: YubaiFont.caption.size, color: YubaiColor.labelSecondary) }
private var categorySeparator: some View { Rectangle().fill(YubaiColor.separator).frame(height: YubaiSize.separator).accessibilityHidden(true) }
private func categoryEntryCount(_ category: String, subcategory: String? = nil, income: Bool, ledger: Ledger) -> Int {
    ledger.activeEntries.filter {
        let choice = ledger.normalizedCategory(for: $0)
        return $0.nature.categoryIncome == income && choice.category == category && (subcategory == nil || choice.subcategory == subcategory)
    }.count
}
private func recordedCount(_ category: String, subcategory: String? = nil, income: Bool, ledger: Ledger) -> some View {
    HStack {
        Text("记过").fixedSize(); Spacer()
        Text("\(categoryEntryCount(category, subcategory: subcategory, income: income, ledger: ledger)) 笔").foregroundStyle(YubaiColor.labelSecondary).fixedSize()
    }.yubaiFont(YubaiFont.row).frame(minHeight: YubaiSize.rowSingle)
}
