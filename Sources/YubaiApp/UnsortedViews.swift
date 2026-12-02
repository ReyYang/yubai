import SwiftUI
import YubaiCore
import YubaiDesignSystem

struct UnsortedUndoNotice: Identifiable {
    let id = UUID()
    let questionID: UUID
    let groupIDs: [String]
    let label: String
    let recovery: UnsortedGroupsUndo
}

struct UnsortedUndoRestoration: Equatable {
    let id = UUID()
    let questionID: UUID
    let groupIDs: [String]
}

/// 整理分类 (canvas C1-Triage / -Source / -Coffee / -None / -Last / -Dark): one bill a screen, the guess
/// already picked in 记一笔's circles, and a button that says what it does: 「餐饮，下一笔」.
struct LetterTriageView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    let entryIDs: [UUID]
    @State private var queue: [UUID] = []
    @State private var index = 0
    @State private var total = 0
    @State private var choice: CategoryAssignment?
    @State private var suggestion: CategoryAssignment?
    /// Picked from 全部 and not among the first nine: it takes the ninth circle.
    @State private var extra: String?
    @State private var rememberParty = true
    @State private var showsSource = false
    /// M42: shut while the next bill crossfades in; both buttons wait for it.
    @State private var gate = CrossfadeGate()
    /// 全部: 记一笔's all-categories panel, hosted on this page so it shows above whatever presents it.
    @State private var allPicker: EntrySheetViewModel?
    private var entry: Entry? {
        guard queue.indices.contains(index), let row = store.ledger.entriesByID[queue[index]], row.deletedAt == nil else { return nil }
        return row
    }
    private var selection: CategoryAssignment { choice ?? suggestion ?? .init(category: Classification.pendingCategory) }
    private var hasSelection: Bool { !Classification.isPending(selection.category) }
    private var isLast: Bool {
        guard index + 1 < queue.count else { return true }
        return !queue[(index + 1)...].contains { id in store.ledger.entriesByID[id].map(pending) == true }
    }
    private func pending(_ entry: Entry) -> Bool { entry.deletedAt == nil && Classification.isPending(entry) }
    private func party(_ entry: Entry) -> String { entry.title.components(separatedBy: " · ")[0] }

    var body: some View {
        let _ = RedrawRenderCounts.hit("triageBody")
        VStack(spacing: .zero) {
            OverviewNavigationBar(title: "整理", counter: total > 0 ? ("\(min(index + 1, total)) / \(total)", "第 \(min(index + 1, total)) 笔，共 \(total) 笔") : nil)
            ScrollView {
                // One spot for the leaving and the coming bill: they crossfade in place.
                ZStack(alignment: .top) {
                  if let entry {
                    TriageCard(entry: entry, account: store.ledger.accountName(entry.accountID),
                               cells: cells(entry), selection: selection.category, guess: suggestion?.category,
                               showsSource: $showsSource, rememberParty: $rememberParty, party: party(entry),
                               columns: typeSize.isAccessibilitySize ? RedrawSpec.triageColumnsAX : EntrySpec.categoryColumns,
                               select: select, all: { openAll(entry) })
                        .id(entry.id)
                        // M42: the next bill crossfades in place; the leaving one takes no touch.
                        .transition(AnyTransition.opacity.passingTouchesWhenLeaving
                            .animation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity)))
                  }
                }
                // The circles, 全部, 原文 and the switch: nothing of the coming bill acts while it crossfades in.
                .modifier(CrossfadeGated(gate: gate, disables: true))
            }
            .scrollIndicators(.hidden)
            bottomBar
        }
        .background(DS.Color.bg.ignoresSafeArea())
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .overlay {
            if let allPicker {
                EntrySheetOverlay(model: allPicker, onClose: { self.allPicker = nil })
                    .id(allPicker.id)
            }
        }
        .accessibilityIdentifier("letterTriage")
        .onAppear {
            guard total == 0 else { return }
            let ids = Set(entryIDs)
            queue = store.ledger.sortedEntries.filter { ids.contains($0.id) && pending($0) }.map(\.id)
            total = queue.count
            if queue.isEmpty { dismiss(); return }
            if let fixture = store.redrawFixture, fixture.isTriage { index = min(fixture.triageIndex, queue.count - 1) }
            prepare()
        }
        .onChange(of: entry?.id) { _, _ in prepare() }
    }

    /// orderedCategories' first nine, then 全部. A guess outside them takes the first circle, a pick from 全部 the ninth.
    private func cells(_ entry: Entry) -> [YubaiCore.Category] {
        let all = store.ledger.current.orderedCategories(income: entry.nature.categoryIncome)
        var shown = Array(all.prefix(RedrawSpec.triageCells))
        if let guess = suggestion?.category, !shown.contains(where: { $0.name == guess }), let category = all.first(where: { $0.name == guess }) {
            shown.insert(category, at: 0)
            shown = Array(shown.prefix(RedrawSpec.triageCells))
        }
        if let extra, !shown.contains(where: { $0.name == extra }), let category = all.first(where: { $0.name == extra }) {
            if shown.count == RedrawSpec.triageCells { shown[shown.count - 1] = category } else { shown.append(category) }
        }
        return shown
    }

    private var bottomBar: some View {
        // The category may be long; the action after it always shows (「…，下一笔」).
        let name = hasSelection ? Classification.displayCategory(selection.category) : nil
        let action = name == nil ? "下一笔" : (isLast ? "完成" : "下一笔")
        let enabled = hasSelection && entry != nil
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: DS.Space.s12) { primary(name, action, enabled: enabled); skip }
            } else {
                HStack(spacing: DS.Space.s12) { skip; primary(name, action, enabled: enabled) }
            }
        }
        .padding(.horizontal, DS.Space.s20)
        .padding(.top, DS.Space.s8)
    }

    private var skip: some View {
        Button { advance() } label: {
            Text("跳过").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink).lineLimit(1)
                .padding(.horizontal, RedrawSpec.buttonSide)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: DS.Size.buttonH)
                .dsPill(DS.Color.surface)
                .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
        .modifier(CrossfadeGated(gate: gate, disables: true))
        .accessibilityIdentifier("skipLetterEntry")
    }

    private func primary(_ name: String?, _ action: String, enabled: Bool) -> some View {
        Button { save() } label: {
            HStack(spacing: .zero) {
                if let name {
                    Text(name).lineLimit(1).truncationMode(.tail)
                    Text("，" + action).lineLimit(1).fixedSize()
                } else {
                    Text(action).lineLimit(1)
                }
            }
            .dsText(DS.Font.tTitle).foregroundStyle(DS.Color.onAccent)
                .padding(.horizontal, RedrawSpec.buttonSide)
                .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
                .dsPill(DS.Color.accent)
                .opacity(enabled ? 1 : RedrawSpec.disabledOpacity)
                .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
        .disabled(!enabled)
        // M42: while the next bill crossfades in, a second tap cannot sort it unseen.
        .modifier(CrossfadeGated(gate: gate, disables: true))
        .accessibilityLabel(name.map { $0 + "，" + action } ?? action)
        .accessibilityIdentifier("saveLetterEntry")
    }

    private func select(_ name: String) {
        guard gate.isOpen else { return }
        withAnimation(DSMotion.animation(.control, reduceMotion: reduced)) {
            choice = name == suggestion?.category ? suggestion : .init(category: name)
        }
    }

    private func openAll(_ entry: Entry) {
        guard gate.isOpen else { return }
        allPicker = store.categoryPicker(for: entry) { picked in
            extra = picked.category
            withAnimation(DSMotion.animation(.control, reduceMotion: reduced)) { choice = picked }
        }
    }

    private func prepare() {
        choice = nil; extra = nil; showsSource = false; rememberParty = true
        if let fixture = store.redrawFixture, fixture.isTriage {
            suggestion = fixture.triageGuess.map { CategoryAssignment(category: $0) }
            choice = fixture.triageChoice.map { CategoryAssignment(category: $0) }
            showsSource = fixture.triageShowsSource
            return
        }
        suggestion = entry.flatMap { CategoryGuesser.guess($0, in: store.ledger.current) }
    }

    private func advance() {
        guard gate.isOpen else { return }
        var next = index + 1
        while queue.indices.contains(next) && store.ledger.entriesByID[queue[next]].map(pending) != true { next += 1 }
        // The gate shuts first, the last bill's page going away included: nothing acts on it while it leaves.
        gate.start()
        if next >= queue.count { dismiss(); return }
        withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduced)) { index = next }
    }

    private func save() {
        guard gate.isOpen, var entry, hasSelection else { return }
        let selected = selection; let remember = rememberParty
        entry.category = selected.category; entry.subcategory = selected.subcategory; entry.subcategoryUserEdited = true
        if entry.nature.uncertain { entry.nature = entry.nature.inflow ? .income : .expense }
        if store.update("分类", showToast: false, { ledger in
            try ManualBookkeeping.edit(entry, in: &ledger)
            try CategoryModel.confirm(selected, entryIDs: [entry.id], includingParty: remember, in: &ledger)
        }) { advance() }
    }
}

/// One bill's card, circles and 以后都这样分 row. Its own view: picking a circle re-renders this, not the page.
private struct TriageCard: View {
    let entry: Entry
    let account: String
    let cells: [YubaiCore.Category]
    let selection: String
    let guess: String?
    @Binding var showsSource: Bool
    @Binding var rememberParty: Bool
    let party: String
    let columns: Int
    let select: (String) -> Void
    let all: () -> Void
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        let _ = RedrawRenderCounts.hit("triageCard")
        VStack(spacing: .zero) {
            summary
                .padding(.horizontal, DS.Space.s16).padding(.top, DS.Space.s8)
            grid.padding(.top, DS.Space.s28)
            DSSwitch(title: "以后「" + party + "」都这样分", isOn: $rememberParty)
                .padding(.horizontal, DS.Space.s16)
                .frame(minHeight: DS.Size.rowBill)
                .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
                .padding(.horizontal, DS.Space.s16).padding(.top, DS.Space.s20)
                .accessibilityIdentifier("sortRememberParty")
        }
        .padding(.bottom, DS.Space.s20)
    }

    private var summary: some View {
        VStack(spacing: DS.Space.s4) {
            Text(ImportStatementText.balanceDate(entry.date) + " · " + account)
                .dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
            Text((entry.nature.inflow ? "+" : "−") + Money.text(entry.amount, currency: false))
                .dsText(DS.Font.nHero).foregroundStyle(DS.Color.ink)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                // SF Rounded's 40 pt line sits lower than the canvas's; measured against C1-Triage.
                .padding(.top, -RedrawSpec.triageAmountTrimTop).padding(.bottom, -RedrawSpec.triageAmountTrimBottom)
            Text(entry.displayTitle).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2)
                .lineLimit(2).accessibilityIdentifier("truncatableName")
            if !entry.note.isEmpty {
                Button {
                    withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) { showsSource.toggle() }
                } label: {
                    HStack(spacing: DS.Space.s4) {
                        Text("原文").dsText(DS.Font.tLabelStrong)
                        DS.Icon.chevronDown.view(size: RedrawSpec.triageChevron, color: DS.Color.accentInk)
                            .rotationEffect(.degrees(showsSource ? 180 : 0))
                    }
                    .foregroundStyle(DS.Color.accentInk)
                    .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }
                .dsPressStyle()
                .accessibilityValue(showsSource ? "已展开" : "已收起")
                .accessibilityIdentifier("sortSourceToggle")
                if showsSource {
                    Text(entry.note).dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(DS.Space.s12)
                        .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                        .padding(.top, DS.Space.s4)
                        .transition(.opacity)
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, DS.Space.s16)
        .padding(.top, RedrawSpec.triageCardTop).padding(.bottom, RedrawSpec.triageCardBottom)
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
    }

    private var grid: some View {
        let items = cells.map(Optional.some) + [nil]
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        return VStack(spacing: DS.Space.s16) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(alignment: .top, spacing: .zero) {
                    ForEach(rows[row].indices, id: \.self) { column in
                        if let category = rows[row][column] { circle(category) }
                        else {
                            EntryCategoryCircle(name: "全部", icon: .catAll, hint: "展开全部分类", action: all)
                                .accessibilityIdentifier("sortCategoryMore")
                        }
                    }
                    ForEach(rows[row].count..<columns, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: DS.Stroke.hairline).accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(.horizontal, DS.Space.s16)
    }

    private func circle(_ category: YubaiCore.Category) -> some View {
        let picked = category.name == selection
        let guessed = category.name == guess
        return EntryCategoryCircle(name: category.name, icon: category.entryIcon, selected: picked, suggested: guessed,
                                   selectedNameColor: DS.Color.ink,
                                   spokenLabel: category.name + (guessed ? "，猜的" : "") + (picked ? "，已选" : "")) {
            select(category.name)
        }
        .accessibilityIdentifier("sortCategory_" + category.name)
    }
}
