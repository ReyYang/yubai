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
        ZStack {
            BudgetPage(period: Finance.spendableBreakdown(store.ledger.current, now: store.ledger.financialNow),
                   budgets: store.ledger.homeBudgets, balanceDetail: balanceDetail,
                   hidden: store.ledger.preferences.hideAmounts, editing: editing, back: { dismiss() },
                   toggleEdit: {
                       withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduceMotion)) { editOverride = !editing }
                   }, edit: { target = $0 }, move: move, openFormulaSource: openFormulaSource, openFact: openFact)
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
    private var balanceDetail: String {
        let accounts = store.ledger.accounts.filter { !$0.archived && ($0.kind == .bank || $0.kind == .cash) }
        let names = accounts.count == 1 ? accounts[0].name : "\(accounts.count) 个账户"
        guard let checked = store.ledger.current.lastReconciledAt else { return names }
        let days = Dates.calendar.dateComponents([.day], from: Dates.day(checked), to: Dates.day(store.ledger.financialNow)).day ?? 0
        return names + " · " + (days <= 0 ? "今天对过" : "\(days) 天前对过")
    }

    /// 这个周期: the bills behind 进账 and 已经花了, on 首页 filtered to this cycle.
    private func openFact(_ fact: BudgetFact, _ period: SpendableBreakdown) {
        let now = store.ledger.financialNow
        let ids = store.ledger.current.entries.filter { entry in
            guard entry.deletedAt == nil, entry.date >= period.cycleStart, entry.date <= now, entry.kind != .adjustment else { return false }
            switch fact {
            case .income: return entry.nature == .income && !entry.intoFixedSavings
            case .spent: return (entry.nature == .expense || entry.nature == .refund) && !entry.fromReserve
            }
        }.map(\.id)
        store.navigation.tabRouteRequest = .overviewBills([], period.interval, Set(ids))
    }

    private func openFormulaSource(_ row: SpendableRow) {
        switch row.kind {
        case .balance, .debt: store.navigation.tabRouteRequest = .assets
        case .savings: store.navigation.tabRouteRequest = .reserve
        case .saving: store.navigation.tabRouteRequest = .savingRule
        case .bills: store.navigation.tabRouteRequest = .cycleBills
        }
    }

    private func move(_ source: UUID, to destination: UUID) {
        guard source != destination else { return }
        _ = store.update("调整预算", entryMotion: false, showToast: false) {
            HomeBudgets.move(source, to: destination, in: &$0)
        }
    }

    private func commit(_ amount: Int64?, target: BudgetAmountTarget) -> Bool {
        store.update("调整预算", entryMotion: false, showToast: false) {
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

private struct BudgetPage: View {
    @Environment(\.dsReduceMotion) private var reduceMotion
    let period: SpendableBreakdown
    let budgets: HomeBudgets
    let balanceDetail: String
    let hidden: Bool
    let editing: Bool
    let back: () -> Void
    let toggleEdit: () -> Void
    let edit: (BudgetAmountTarget) -> Void
    let move: (UUID, UUID) -> Void
    let openFormulaSource: (SpendableRow) -> Void
    let openFact: (BudgetFact, SpendableBreakdown) -> Void

    var body: some View {
        let _ = HomeRenderCounts.increment("budgetBody")
        VStack(spacing: .zero) {
            navigation
            ScrollView {
                // Reduce Motion: the two pages crossfade; nothing slides or resizes.
                Group {
                    if editing { editor }
                    else { summary }
                }.transition(.opacity.animation(DSMotion.animation(.stateChange, reduceMotion: reduceMotion, property: .opacity)))
            }
            .contentMargins(.horizontal, DS.Space.s20)
            .contentMargins(.bottom, DS.Space.s20)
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
        let rows = budgets.ordered.sorted { $0.fraction > $1.fraction }.map { HomeDisplay.dsBudget($0, hidden: hidden) }
        let amber = rows.filter(\.isWarning)
        let calm = rows.filter { !$0.isWarning }
        return VStack(alignment: .leading, spacing: .zero) {
            // Spend-Formula: the title bar already says 还能花; only 超支 or 这个月花了 need their own label.
            if period.headlineTitle != "还能花" {
                Text(period.headlineTitle).dsText(DS.Font.tSub)
                    .foregroundStyle(period.showsSpendableDeficit ? DS.Color.warnInk : DS.Color.ink3)
            }
            Text(HomeDisplay.money(period.headlineAmount, hidden: hidden))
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
                                        + (hidden ? "金额已隐藏" : HomeDisplay.money(abs(row.amount), hidden: false)))
                    .accessibilityIdentifier("formulaRow_" + row.kind.rawValue)
                DS.Color.separator.frame(height: DS.Stroke.hairline)
            }
            // Spend-Formula: the sum is the last line — 还能花, or amber 超支.
            let over = period.showsSpendableDeficit
            let title = over ? "超支" : "还能花"
            formulaLine(title, detail: nil, sign: "=", amount: period.spendableDisplayAmount,
                        tint: over ? DS.Color.warnInk : DS.Color.ink, strong: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title + "，等于 " + HomeDisplay.money(period.spendableDisplayAmount, hidden: hidden))
                .accessibilityIdentifier("formulaRow_result")
        }.padding(.vertical, HomeSpec.formulaCardVertical).padding(.horizontal, DS.Space.s16)
            .dsSurface(DS.Color.raised, radius: DS.Radius.m)
            .accessibilityElement(children: .contain).accessibilityIdentifier("formulaCard")
    }

    private func detail(_ row: SpendableRow) -> String? {
        switch row.kind {
        case .balance: balanceDetail
        case .bills: BudgetPageDate.text(period.cycleEnd) + " 前"
        case .debt, .savings, .saving: nil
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
            Text(HomeDisplay.money(amount, hidden: hidden)).dsText(DS.Font.nSpine)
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
                factLine("进账", amount: HomeDisplay.signed(period.income, hidden: hidden),
                         tint: period.income > 0 ? DS.Color.accentInk : DS.Color.ink, fact: .income)
                DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16)
                factLine("已经花了", amount: HomeDisplay.signed(-period.spent, hidden: hidden), tint: DS.Color.ink, fact: .spent)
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

    private var editor: some View {
        VStack(alignment: .leading, spacing: DS.Space.s12) {
            section("首页显示", rows: budgets.home, draggable: true)
            section("不在首页", rows: budgets.other, draggable: false)
            if !budgets.unbudgeted.isEmpty {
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
        }.padding(.top, DS.Space.s8)
    }

    private func heading(_ title: String) -> some View {
        Text(title).dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink3)
            .accessibilityAddTraits(.isHeader)
    }

    private func section(_ title: String, rows: ArraySlice<HomeBudget>, draggable: Bool) -> some View {
        VStack(alignment: .leading, spacing: .zero) {
            heading(title).padding(.bottom, DS.Space.s4)
            ForEach(rows) { row in
                if row.id != rows.first?.id { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                if draggable {
                    editRow(row, draggable: true)
                        .dropDestination(for: String.self) { items, _ in
                            guard let source = items.first.flatMap(UUID.init(uuidString:)),
                                  budgets.home.contains(where: { $0.id == source }), source != row.id else { return false }
                            move(source, row.id)
                            return true
                        }
                        .accessibilityActions {
                            if let index = budgets.home.firstIndex(where: { $0.id == row.id }) {
                                if index > budgets.home.startIndex {
                                    Button("上移") { move(row.id, budgets.home[index - 1].id) }
                                }
                                if index + 1 < budgets.home.endIndex {
                                    Button("下移") { move(row.id, budgets.home[index + 1].id) }
                                }
                            }
                        }
                } else { editRow(row, draggable: false) }
            }
        }
    }

    private func editRow(_ row: HomeBudget, draggable: Bool) -> some View {
        HStack(spacing: DS.Space.s12) {
            VStack(alignment: .leading, spacing: HomeSpec.heroLabelGap) {
                Text(row.name).dsText(draggable ? HomeSpec.doneText : DS.Font.tLabelStrong)
                    .foregroundStyle(DS.Color.ink2).lineLimit(1)
                Text("已花 " + HomeDisplay.money(row.spent, hidden: hidden)).dsText(DS.Font.tCaption)
                    .monospacedDigit().foregroundStyle(DS.Color.ink3)
            }.dsFillWidth()
            Button { edit(.init(row)) } label: {
                Text(HomeDisplay.money(row.baseAmount, hidden: hidden))
                    .dsText(draggable ? DS.Font.nSpine : HomeSpec.billName).fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(DS.Color.ink).fixedSize()
                    .padding(.horizontal, DS.Space.s12)
                    .frame(minWidth: HomeSpec.amountPillWidth, minHeight: HomeSpec.amountPill, alignment: .trailing)
                    .dsPill(DS.Color.surface)
                    .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin).contentShape(Rectangle())
            }.buttonStyle(EntryTactileButtonStyle()).accessibilityLabel(row.name + " 预算")
                .accessibilityValue(HomeDisplay.money(row.baseAmount, hidden: hidden))
                .accessibilityIdentifier("editBudget_" + row.name)
            if draggable {
                VStack(spacing: HomeSpec.gap6) {
                    Capsule(style: .continuous).fill(DS.Color.chevron)
                    Capsule(style: .continuous).fill(DS.Color.chevron)
                }.frame(width: HomeSpec.chevron, height: DS.Space.s8)
                    .frame(width: DS.Size.tapMin, height: DS.Size.tapMin).contentShape(Rectangle())
                    .draggable(row.id.uuidString)
                    .accessibilityElement(children: .ignore).accessibilityLabel("拖动" + row.name).accessibilityIdentifier("dragBudget_" + row.name)
            }
        }.frame(minHeight: draggable ? HomeSpec.budgetRow : DS.Size.rowBill)
            .contentShape(Rectangle())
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
               balanceDetail: "招行储蓄卡 · 今天对过", hidden: false, editing: false,
               back: {}, toggleEdit: {}, edit: { _ in }, move: { _, _ in }, openFormulaSource: { _ in }, openFact: { _, _ in })
}
#endif
