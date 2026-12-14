import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// 常用: long-press 记一笔. One tap records with undo; 编辑常用 opens the list.
struct QuickRepeatMenu: View {
    struct Item: Identifiable {
        let id: String
        let purpose: String
        let amount: Int64
        let nature: Nature
        let entry: EntryHistory.Repeat?
    }
    @Environment(AppStore.self) private var store
    let dismiss: () -> Void
    @State private var items: [Item] = QuickRepeatMenu.fixtureItems ?? []

    // canvas Home.dc.html: oftenRows
    private static let fixtureItems: [Item]? = HomeFixture.current?.isOften == true
        ? [("午饭", 2_500), ("地铁", 400), ("咖啡", 1_800), ("房租", 350_000)].map { Item(id: $0.0, purpose: $0.0, amount: $0.1, nature: .expense, entry: nil) }
        : nil

    var body: some View {
        OftenMenuCard(rows: items.map { ($0.id, $0.purpose, amountLabel($0)) },
                      onRow: { index in record(items[index]) },
                      onEdit: { dismiss(); store.navigation.sheetSource = nil; store.navigation.sheet = .frequentEntries })
            .task(id: store.ledger.ledgerRevision) {
                guard QuickRepeatMenu.fixtureItems == nil else { return }
                let ledger = store.ledger.current, now = Dates.now
                let value = await Task.detached(priority: .userInitiated) { EntryHistory.repeats(in: ledger, now: now, limit: HomeSpec.oftenRows) }.value
                guard !Task.isCancelled else { return }
                items = value.map { Item(id: $0.id, purpose: $0.purpose, amount: $0.amount, nature: $0.nature, entry: $0) }
            }
    }

    private func amountLabel(_ item: Item) -> String {
        let text = Money.text(item.amount, currency: false)
        return item.nature == .income ? "+" + text : text
    }

    private func record(_ item: Item) {
        // Not a home entry session: the save shows the undo toast instead of the receipt highlight.
        defer { dismiss() }
        guard let entry = item.entry else { return }
        let now = Dates.now
        do {
            let change = try EntryHistory.repeatChange(entry, in: store.ledger.current, now: now)
            let saved = store.apply(change, label: "记一笔", finishing: { ledger in
                for case .addEntry(let draft) in change.items where !draft.nature.paired && !Classification.isPending(draft.category) {
                    let choice = CategoryAssignment(category: draft.category, subcategory: draft.subcategory)
                    if SubcategoryClassifier.valid(choice, in: ledger, nature: draft.nature) { try CategoryModel.confirm(choice, entryIDs: [draft.id], in: &ledger) }
                }
            })
            guard saved else { return }
            store.setEntrySaveToast("已记下 1 笔")
            store.finishEntrySaveMotion()
        } catch { store.navigation.error = error.localizedDescription }
    }
}

/// The 常用 card: rows 48, a 6 pt band, then 编辑常用.
struct OftenMenuCard: View {
    let rows: [(id: String, name: String, amount: String)]
    var onRow: (Int) -> Void = { _ in }
    var onEdit: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(spacing: .zero) {
            VStack(spacing: .zero) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    Button { onRow(index) } label: {
                        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.s4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: DS.Space.s8))
                        layout {
                            Text(row.name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1).dsFillWidth()
                            Text(row.amount).dsText(HomeSpec.oftenAmount)
                                .foregroundStyle(row.amount.hasPrefix("+") ? DS.Color.accentInk : DS.Color.ink2)
                                .fixedSize()
                        }.frame(maxWidth: .infinity, minHeight: HomeSpec.oftenRow).contentShape(Rectangle())
                    }.dsPressStyle().accessibilityIdentifier("quickRepeat_\(index)")
                        .accessibilityLabel(row.name + "，" + row.amount + "，记下")
                        .overlay(alignment: .top) { if index > 0 { DS.Color.separator.frame(height: DS.Stroke.hairline) } }
                }
            }.padding(.horizontal, DS.Space.s16)
            if !rows.isEmpty { DS.Color.separator.frame(height: HomeSpec.oftenBand) }
            Button(action: onEdit) {
                Text("编辑常用").dsText(DS.Font.tBody).foregroundStyle(DS.Color.accentInk)
                    .frame(maxWidth: .infinity, minHeight: HomeSpec.oftenRow, alignment: .leading)
                    .padding(.horizontal, DS.Space.s16).contentShape(Rectangle())
            }.dsPressStyle().accessibilityIdentifier("manageQuickRepeats")
        }
        .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : HomeSpec.oftenWidth)
        .background(DS.Color.raised).clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous))
        .dsShadow(DS.Shadow.float)
        .accessibilityElement(children: .contain).accessibilityIdentifier("quickRepeatMenu")
    }
}

/// Scrim under the bottom bar and the menu above 记一笔, scaling from the button.
struct QuickRepeatOverlay: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            if store.navigation.oftenMenu {
                DS.Color.scrim.ignoresSafeArea().contentShape(Rectangle())
                    .onTapGesture(perform: close).accessibilityHidden(true)
                    .transition(.opacity)
                QuickRepeatMenu(dismiss: close)
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.bottom, HomeSpec.oftenBottom)
                    .transition(reduceMotion ? .opacity : .scale(scale: DSInteraction.floatScale, anchor: .bottom).combined(with: .opacity))
            }
        }.ignoresSafeArea(.container, edges: .bottom)
            .animation(DSMotion.animation(.menu, reduceMotion: reduceMotion, property: .opacity), value: store.navigation.oftenMenu)
            .sensoryFeedback(.impact(weight: .medium), trigger: store.navigation.oftenMenu) { _, open in open }
    }

    private func close() { store.navigation.oftenMenu = false }
}
