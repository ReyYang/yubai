import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

struct BudgetDetailView: View {
    var initialCategory: String? = nil
    var startsEditing = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsReduceMotion) private var reduceMotion
    @State private var editOverride: Bool?
    private var editing: Bool { editOverride ?? (startsEditing || initialCategory != nil) }
    @State private var target: BudgetAmountTarget?
    @State private var loaded = false

    var body: some View {
        let period = Finance.spendableBreakdown(store.ledger.current, now: store.ledger.financialNow)
        ZStack {
            BudgetPage(period: period, budgets: store.ledger.homeBudgets, balanceDetail: balanceDetail(for: period), editing: editing, back: { dismiss() },
                   toggleEdit: {
                       withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduceMotion)) { editOverride = !editing }
                   },
                   edit: { target = $0 },
                   deleteBudget: deleteBudget,
                   moveOffsets: moveOffsets,
                   openFormulaSource: openFormulaSource,
                   openFact: openFact)
                .accessibilityHidden(target != nil)
                .allowsHitTesting(target == nil)
            if let target {
                AmountKeypadOverlay(title: target.title, initial: target.amount, identifier: "budgetKeypad", deletable: target.id != nil,
                                    close: { self.target = nil }, commit: { commit($0, target: target) })
                    .id(target)
            }
        }
            .dsEdgeSwipeBack()
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let category = initialCategory {
                    let current = store.ledger.homeBudgets.ordered
                        .first { $0.categories.contains(category) }
                    target = current.map(BudgetAmountTarget.init) ?? BudgetAmountTarget(category: category)
                }
            }
    }

    /// Spend-Formula: which cash the first line adds up, and when it was last checked against the bank.
    private func balanceDetail(for period: SpendableBreakdown) -> String {
        let accountIDs = Set(period.rows.first { $0.kind == .balance }?.accountIDs ?? [])
        let accounts = store.ledger.accounts.filter { accountIDs.contains($0.id) }
        let names = accounts.count == 1 ? accounts[0].name : "\(accounts.count) 个账户"
        guard let checked = store.ledger.current.lastReconciledAt else { return names }
        let days = Dates.calendar.dateComponents([.day], from: Dates.day(checked), to: Dates.day(store.ledger.financialNow)).day ?? 0
        return names + " · " + (days <= 0 ? "今天对过" : "\(days) 天前对过")
    }

    /// Use the formula's membership, which can include income posted before the cycle.
    private func openFact(_ fact: BudgetFact, _ period: SpendableBreakdown) {
        let ids = fact == .income ? period.incomeEntryIDs : period.spentEntryIDs
        store.navigation.tabRouteRequest = .filteredBills(entryIDs: ids)
    }

    private func openFormulaSource(_ row: SpendableRow) {
        switch row.kind {
        case .balance, .debt: store.navigation.tabRouteRequest = .assets
        case .savings: store.navigation.tabRouteRequest = .reserve
        case .saving: store.navigation.tabRouteRequest = .savingRule
        case .bills: store.navigation.tabRouteRequest = .cycleBills
        }
    }

    private func moveOffsets(_ source: IndexSet, to destination: Int) {
        _ = store.update("调整预算", entryMotion: false, showToast: false) {
            HomeBudgets.move(fromOffsets: source, toOffset: destination, in: &$0)
        }
    }

    private func deleteBudget(_ row: HomeBudget) {
        _ = store.update("删除预算", entryMotion: false, toast: "已删「\(row.name)」预算") {
            try HomeBudgets.set(nil, id: row.id, category: nil, in: &$0, now: store.ledger.financialNow)
        }
    }

    private func commit(_ amount: Int64?, target: BudgetAmountTarget) -> Bool {
        if amount == nil {
            return store.update("删除预算", entryMotion: false, toast: "已删「\(target.title)」预算") {
                try HomeBudgets.set(nil, id: target.id, category: target.category, in: &$0, now: store.ledger.financialNow)
            }
        }
        return store.update("调整预算", entryMotion: false, showToast: false) {
            try HomeBudgets.set(amount, id: target.id, category: target.category, in: &$0, now: store.ledger.financialNow)
        }
    }
}

private struct BudgetAmountTarget: Hashable {
    let id: UUID?
    let category: String?
    let title: String
    let amount: Int64

    init(_ budget: HomeBudget) {
        id = budget.id
        category = nil
        title = budget.name
        amount = budget.baseAmount
    }

    init(category: String) {
        id = nil
        self.category = category
        title = Classification.displayCategory(category)
        amount = 0
    }
}

enum BudgetFact { case income, spent }

private enum BudgetEditorItem: Identifiable, Equatable {
    case budget(HomeBudget, index: Int)
    case otherHeader

    var id: String {
        switch self {
        case .budget(let row, _): row.id.uuidString
        case .otherHeader: "budgetOtherHeader"
        }
    }

    var isBudget: Bool {
        if case .budget = self { return true }
        return false
    }
}

private struct BudgetPage: View {
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    let period: SpendableBreakdown
    let budgets: HomeBudgets
    let balanceDetail: String
    let editing: Bool
    let back: () -> Void
    let toggleEdit: () -> Void
    let edit: (BudgetAmountTarget) -> Void
    let deleteBudget: (HomeBudget) -> Void
    let moveOffsets: (IndexSet, Int) -> Void
    let openFormulaSource: (SpendableRow) -> Void
    let openFact: (BudgetFact, SpendableBreakdown) -> Void

    private var editorItems: [BudgetEditorItem] {
        let ordered = budgets.ordered
        guard ordered.count > HomeBudgets.homeCount else {
            return ordered.enumerated().map { .budget($1, index: $0) }
        }
        let home = ordered.prefix(HomeBudgets.homeCount).enumerated().map { BudgetEditorItem.budget($1, index: $0) }
        let other = ordered.dropFirst(HomeBudgets.homeCount).enumerated().map {
            BudgetEditorItem.budget($1, index: $0 + HomeBudgets.homeCount)
        }
        return home + [.otherHeader] + other
    }

    var body: some View {
        let _ = HomeRenderCounts.increment("budgetBody")
        VStack(spacing: .zero) {
            navigation
            Group {
                if editing {
                    editorList
                } else {
                    ScrollView {
                        summary
                    }
                    .contentMargins(.horizontal, DS.Space.s20)
                    .contentMargins(.bottom, DS.Space.s20)
                }
            }
            .transition(.opacity.animation(DSMotion.animation(.stateChange, reduceMotion: reduceMotion, property: .opacity)))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("formulaPage")
        }.background(DS.Color.bg.ignoresSafeArea())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(editing ? "spendingPartsPage" : "budgetDetail")
    }

    private var navigation: some View {
        ZStack {
            Text("还能花").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: back) {
                    DSIconView(icon: .back, size: HomeSpec.navIcon, color: DS.Color.ink)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                }.dsPressStyle().accessibilityLabel("返回").accessibilityIdentifier("BackButton")
                Spacer(minLength: .zero)
                Button(action: toggleEdit) {
                    Text(editing ? "完成" : "调整").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.accentInk)
                }.dsPressStyle().accessibilityIdentifier("toggleBudgetEditing")
            }
        }.padding(.horizontal, DS.Space.s20).frame(minHeight: DS.Size.tapMin)
    }

    private var summary: some View {
        let rows = budgets.ordered.sorted { $0.fraction > $1.fraction }.map { HomeDisplay.dsBudget($0) }
        let amber = rows.filter(\.isWarning)
        let calm = rows.filter { !$0.isWarning }
        return VStack(alignment: .leading, spacing: .zero) {
            // Spend-Formula: the title bar already says 还能花; only 超支 or 这个月花了 need their own label.
            if period.headlineTitle != "还能花" {
                Text(period.headlineTitle).dsText(DS.Font.tSub)
                    .foregroundStyle(period.showsSpendableDeficit ? DS.Color.warnInk : DS.Color.ink3)
            }
            Text(Money.text(period.headlineAmount, currency: false))
                .dsText(DS.Font.nHero, maxScale: HomeSpec.heroMaxScale)
                .foregroundStyle(period.showsSpendableDeficit ? DS.Color.warnInk : DS.Color.ink)
                .lineLimit(1).minimumScaleFactor(HomeSpec.heroMinimumScale)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(DSMotion.animation(.number, reduceMotion: reduceMotion), value: period.headlineAmount)
                .accessibilityIdentifier("formulaResult")
            Text("\(BudgetPageDate.text(period.cycleStart)) – \(BudgetPageDate.text(period.cycleEnd)) · 还剩 \(HomeDisplay.daysLeft(period)) 天")
                .dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
            formula.padding(.top, DS.Space.s20)
            facts.padding(.top, DS.Space.s28)
            if !amber.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: HomeSpec.budgetTileGap) {
                    ForEach(amber) { DSAmberTile(budget: $0) }
                }.padding(.top, DS.Space.s20)
            }
            if !calm.isEmpty {
                LazyVStack(spacing: .zero) {
                    ForEach(calm) { row in
                        if row.id != calm.first?.id { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                        DSBudgetRow(budget: row)
                    }
                }.padding(.top, HomeSpec.calmTop)
            }
        }.dsFillWidth().padding(.top, DS.Space.s8)
    }

    private var formula: some View {
        VStack(spacing: .zero) {
            ForEach(period.rows) { row in
                let sign = row.amount < 0 ? "−" : row.kind != .balance && row.amount > 0 ? "+" : ""
                Button {
                    openFormulaSource(row)
                } label: {
                    formulaLine(row.title, detail: detail(row), sign: sign, amount: abs(row.amount),
                                tint: row.kind == .balance ? DS.Color.ink : DS.Color.ink2, strong: false)
                }.buttonStyle(EntryTactileButtonStyle())
                    .accessibilityLabel(row.title + "，" + (sign == "−" ? "减 " : sign == "+" ? "加 " : "")
                                        + (Money.text(abs(row.amount), currency: false)))
                    .accessibilityIdentifier("formulaRow_" + row.kind.rawValue)
                DS.Color.separator.frame(height: DS.Stroke.hairline)
            }
            // Spend-Formula: the sum is the last line — 还能花, or amber 超支.
            let over = period.showsSpendableDeficit
            let title = over ? "超支" : "还能花"
            formulaLine(title, detail: nil, sign: "=", amount: period.spendableDisplayAmount,
                        tint: over ? DS.Color.warnInk : DS.Color.ink, strong: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title + "，等于 " + Money.text(period.spendableDisplayAmount, currency: false))
                .accessibilityIdentifier("formulaRow_result")
        }.padding(.vertical, HomeSpec.formulaCardVertical).padding(.horizontal, DS.Space.s16)
            .dsSurface(DS.Color.raised, radius: DS.Radius.m)
            .accessibilityElement(children: .contain).accessibilityIdentifier("formulaCard")
    }

    private func detail(_ row: SpendableRow) -> String? {
        switch row.kind {
        case .balance: return balanceDetail
        case .bills: return BudgetPageDate.text(period.cycleEnd) + " 前"
        case .saving:
            var parts: [String] = []
            if case .share(let percent) = row.setting {
                parts.append("进账的 \(percent)%")
            }
            if period.paybackSaving > 0 {
                parts.append("含补上期 " + Money.text(period.paybackSaving, currency: false))
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .debt, .savings: return nil
        }
    }

    private func formulaLine(_ name: String, detail: String?, sign: String, amount: Int64, tint: Color, strong: Bool) -> some View {
        HStack(spacing: DS.Space.s8) {
            VStack(alignment: .leading, spacing: .zero) {
                Text(name).dsText(strong ? DS.Font.tLabelStrong : DS.Font.tLabel).foregroundStyle(tint)
                if let detail {
                    Text(detail).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3).lineLimit(1)
                }
            }.dsFillWidth()
            Text(sign).dsText(DS.Font.tLabel).frame(width: HomeSpec.formulaSign).foregroundStyle(DS.Color.ink3)
            Text(Money.text(amount, currency: false)).dsText(DS.Font.nSpine)
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .frame(minWidth: HomeSpec.formulaAmount, alignment: .trailing)
        }.padding(.vertical, DS.Space.s4).frame(minHeight: HomeSpec.formulaRow).contentShape(Rectangle())
    }

    /// Spend-Formula 这个周期: what came in and went out, for reference; neither is in the sum.
    private var facts: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            Text("这个周期").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink2)
                .padding(.horizontal, DS.Space.s4).accessibilityAddTraits(.isHeader)
            VStack(spacing: .zero) {
                factLine("进账", amount: HomeDisplay.signed(period.income),
                         tint: period.income > 0 ? DS.Color.accentInk : DS.Color.ink, fact: .income)
                DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16)
                factLine("已经花了", amount: HomeDisplay.signed(-period.spent), tint: DS.Color.ink, fact: .spent)
            }.dsSurface(DS.Color.raised, radius: DS.Radius.m)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("formulaFacts")
    }

    private func factLine(_ name: String, amount: String, tint: Color, fact: BudgetFact) -> some View {
        Button { openFact(fact, period) } label: {
            HStack(spacing: DS.Space.s8) {
                Text(name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).dsFillWidth()
                Text(amount).dsText(HomeSpec.factAmount).foregroundStyle(tint).lineLimit(1)
                    .minimumScaleFactor(HomeSpec.numberMinimumScale)
                DSIconView(icon: .chevron, size: HomeSpec.chevron, color: DS.Color.chevron)
            }.padding(.horizontal, DS.Space.s16).frame(minHeight: HomeSpec.factRow).contentShape(Rectangle())
                .accessibilityElement(children: .combine)
        }.buttonStyle(EntryTactileButtonStyle())
            .accessibilityIdentifier(fact == .income ? "formulaFact_income" : "formulaFact_spent")
    }

    /// OpenDesign yhu-8-design.html (3A): single List supporting fluid drag reorder across
    /// the top-3「首页显示 / 不在首页」boundary, leading soft「−」delete, and native swipe delete.
    private var editorList: some View {
        let items = editorItems
        let totalCount = budgets.ordered.count
        return List {
            if !budgets.ordered.isEmpty {
                sectionHeading("首页显示")
                    .padding(.top, DS.Space.s8)
                    .padding(.horizontal, DS.Space.s20)
                    .dsPlainRow()
                ForEach(items) { item in
                    BudgetEditorItemRow(
                        item: item,
                        totalCount: totalCount,
                        scale: displayScale,
                        edit: edit,
                        deleteBudget: deleteBudget,
                        moveOffsets: moveOffsets
                    )
                }
                .onMove { source, destination in
                    handleMove(source: source, destination: destination, in: items, totalCount: totalCount)
                }
            }
            if !budgets.unbudgeted.isEmpty {
                VStack(alignment: .leading, spacing: DS.Space.s8) {
                    heading("没设预算")
                    ChipFlow {
                        ForEach(budgets.unbudgeted, id: \.self) { category in
                            Button { edit(.init(category: category)) } label: {
                                HStack(spacing: HomeSpec.gap6) {
                                    DSIconView(icon: .add, size: DS.Font.tSub.size, color: DS.Color.accentInk)
                                    Text(Classification.displayCategory(category)).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2)
                                }.padding(.horizontal, DS.Space.s12).frame(minHeight: DS.Size.iconTile).dsPill(DS.Color.surface)
                            }.buttonStyle(EntryTactileButtonStyle()).accessibilityIdentifier("newBudget_" + category)
                        }
                    }
                }
                .padding(.top, DS.Space.s20)
                .padding(.horizontal, DS.Space.s20)
                .dsPlainRow()
            }
            Color.clear.frame(height: DS.Space.s28).dsPlainRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, .zero)
        .sensoryFeedback(DSMotion.Haptic.toggle, trigger: budgets.ordered.map(\.id))
    }

    private func handleMove(source: IndexSet, destination: Int, in items: [BudgetEditorItem], totalCount: Int) {
        let budgetSources = IndexSet(source.compactMap { index -> Int? in
            guard items.indices.contains(index), case .budget(_, let budgetIndex) = items[index] else { return nil }
            return budgetIndex
        })
        guard !budgetSources.isEmpty else { return }
        let clampedDestination = min(max(0, destination), items.count)
        var budgetDestination = items.prefix(clampedDestination).filter(\.isBudget).count
        if let firstSource = budgetSources.first,
           let dividerIndex = items.firstIndex(of: .otherHeader) {
            // Dragging from「不在首页」right above the divider promotes it into the 3rd「首页显示」slot.
            if firstSource >= HomeBudgets.homeCount && clampedDestination == dividerIndex {
                budgetDestination = max(0, HomeBudgets.homeCount - 1)
            }
            // Dragging from「首页显示」right below the divider demotes it into the first「不在首页」slot.
            if firstSource < HomeBudgets.homeCount && clampedDestination == dividerIndex + 1 {
                budgetDestination = min(totalCount, HomeBudgets.homeCount + 1)
            }
        }
        moveOffsets(budgetSources, budgetDestination)
    }

    private func heading(_ title: String) -> some View {
        Text(title).dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink3)
            .accessibilityAddTraits(.isHeader)
    }

    private func sectionHeading(_ title: String) -> some View {
        HStack(spacing: DS.Space.s8) {
            heading(title)
            DS.Color.separator.frame(height: DS.Stroke.hairline)
        }
        .padding(.vertical, DS.Space.s4)
    }
}

/// Unary List row so SwiftUI keeps the List fast path while supporting `.moveDisabled` on the section divider.
private struct BudgetEditorItemRow: View {
    let item: BudgetEditorItem
    let totalCount: Int
    let scale: CGFloat
    let edit: (BudgetAmountTarget) -> Void
    let deleteBudget: (HomeBudget) -> Void
    let moveOffsets: (IndexSet, Int) -> Void

    var body: some View {
        VStack(spacing: .zero) {
            switch item {
            case .otherHeader:
                HStack(spacing: DS.Space.s8) {
                    Text("不在首页").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink3)
                        .accessibilityAddTraits(.isHeader)
                    DS.Color.separator.frame(height: DS.Stroke.hairline)
                }
                .padding(.top, DS.Space.s16)
                .padding(.bottom, DS.Space.s4)
                .padding(.horizontal, DS.Space.s20)
            case .budget(let row, let index):
                let isHome = index < HomeBudgets.homeCount
                let isLastInGroup = index == HomeBudgets.homeCount - 1 || index == totalCount - 1
                HStack(spacing: DS.Space.s8) {
                    Button { deleteBudget(row) } label: {
                        DSIconView(icon: .minus, size: HomeSpec.budgetDeleteIcon, color: DS.Color.warnStrong)
                            .frame(width: HomeSpec.budgetDeleteDot, height: HomeSpec.budgetDeleteDot)
                            .background(DS.Color.warnSoft, in: Circle())
                            .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(EntryTactileButtonStyle())
                    .accessibilityLabel("删除" + row.name + "预算")
                    .accessibilityIdentifier("deleteBudget_" + row.name)

                    VStack(alignment: .leading, spacing: HomeSpec.heroLabelGap) {
                        Text(row.name).dsText(isHome ? HomeSpec.doneText : DS.Font.tLabelStrong)
                            .foregroundStyle(DS.Color.ink).lineLimit(1)
                        Text("已花 " + Money.text(row.spent, currency: false)).dsText(DS.Font.tCaption)
                            .monospacedDigit().foregroundStyle(DS.Color.ink3)
                    }.dsFillWidth()

                    Button { edit(.init(row)) } label: {
                        Text(Money.text(row.baseAmount, currency: false))
                            .dsText(isHome ? DS.Font.nSpine : HomeSpec.billName).fontWeight(.semibold).monospacedDigit()
                            .foregroundStyle(DS.Color.ink).fixedSize()
                            .padding(.horizontal, DS.Space.s12)
                            .frame(minWidth: HomeSpec.amountPillWidth, minHeight: HomeSpec.amountPill, alignment: .trailing)
                            .dsPill(DS.Color.surface)
                            .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin).contentShape(Rectangle())
                    }
                    .buttonStyle(EntryTactileButtonStyle())
                    .accessibilityLabel(row.name + " 预算")
                    .accessibilityValue(Money.text(row.baseAmount, currency: false))
                    .accessibilityIdentifier("editBudget_" + row.name)

                    DSIconView(icon: .drag, size: HomeSpec.budgetDragIcon, color: DS.Color.chevron)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("拖动" + row.name)
                        .accessibilityIdentifier("dragBudget_" + row.name)
                }
                .padding(.leading, DS.Space.s12)
                .padding(.trailing, DS.Space.s12)
                .frame(minHeight: HomeSpec.budgetRow)
                .overlay(alignment: .bottom) {
                    if !isLastInGroup {
                        DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.horizontal, DS.Space.s20)
                    }
                }
                .contentShape(Rectangle())
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(DS.Color.bg)
        .moveDisabled(!item.isBudget)
        .deleteDisabled(!item.isBudget)
        .modifier(BudgetRowSwipe(item: item, totalCount: totalCount, scale: scale, deleteBudget: deleteBudget, moveOffsets: moveOffsets))
    }
}

private struct BudgetRowSwipe: ViewModifier {
    let item: BudgetEditorItem
    let totalCount: Int
    let scale: CGFloat
    let deleteBudget: (HomeBudget) -> Void
    let moveOffsets: (IndexSet, Int) -> Void

    func body(content: Content) -> some View {
        if case .budget(let row, let index) = item {
            content
                .nativeSwipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) { deleteBudget(row) } label: {
                        Label { Text("删除") } icon: { DS.Icon.delete.templateImage(size: HomeSpec.swipeIcon, scale: scale) }
                    }.tint(DS.Color.warnStrong)
                }
                .accessibilityActions {
                    if index > 0 { Button("上移") { moveOffsets(IndexSet(integer: index), index - 1) } }
                    if index + 1 < totalCount { Button("下移") { moveOffsets(IndexSet(integer: index), index + 2) } }
                    if index >= HomeBudgets.homeCount { Button("移到首页显示") { moveOffsets(IndexSet(integer: index), 0) } }
                    Button("删除预算") { deleteBudget(row) }
                }
        } else {
            content
        }
    }
}

enum BudgetPageDate {
    static func text(_ date: Date) -> String {
        let components = Dates.calendar.dateComponents([.month, .day], from: date)
        return String(format: "%02d.%02d", components.month ?? 1, components.day ?? 1)
    }
}

#if DEBUG
#Preview("还能花") {
    let fixture = HomeFixture.budget(.view)
    let ledger = fixture.makeLedger().ledger
    BudgetPage(period: Finance.spendableBreakdown(ledger, now: fixture.now), budgets: HomeBudgets(in: ledger, now: fixture.now),
               balanceDetail: "招行储蓄卡 · 今天对过", editing: false,
               back: {}, toggleEdit: {}, edit: { _ in }, deleteBudget: { _ in }, moveOffsets: { _, _ in },
               openFormulaSource: { _ in }, openFact: { _, _ in })
}
#endif
