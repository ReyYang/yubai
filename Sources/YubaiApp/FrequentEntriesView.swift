import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// canvas yhu-8/yhu8-Specs.dc.html (2A): pure manual「常用」management with native swipe delete,
/// drag reorder, in-place edit, and 30-day frequent suggestion chips in the create drawer.
struct FrequentEntriesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsDrawerDismiss) private var drawerDismiss
    @Environment(\.yubaiSheetSurface) private var inSheet
    @Environment(\.displayScale) private var displayScale
    @State private var items: [EntryHistory.Repeat] = []
    @State private var suggestions: [EntryHistory.Repeat] = []
    @State private var editorDraft: FrequentDraft?

    private var expenseCategories: [YubaiCore.Category] {
        store.ledger.current.selectableCategories.filter { !$0.income }
    }

    private var incomeCategories: [YubaiCore.Category] {
        store.ledger.current.selectableCategories.filter(\.income)
    }

    private var usableAccounts: [Account] {
        store.ledger.current.visibleAccounts.filter { !$0.archived }
    }

    var body: some View {
        ZStack {
            VStack(spacing: .zero) {
                header
                if items.isEmpty {
                    emptyBody
                } else {
                    listBody
                }
            }
            .background(DS.Color.bg.ignoresSafeArea())
            .accessibilityHidden(editorDraft != nil)
            .allowsHitTesting(editorDraft == nil)

            if let draft = editorDraft {
                FrequentEntryEditorOverlay(
                    initial: draft,
                    suggestions: draft.editingID == nil ? suggestions : [],
                    expenseCategories: expenseCategories,
                    incomeCategories: incomeCategories,
                    accounts: usableAccounts,
                    close: { editorDraft = nil },
                    save: { saveDraft($0) },
                    delete: { id, purpose in
                        editorDraft = nil
                        deleteItem(id: id, purpose: purpose)
                    }
                )
                .id(draft.token)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("frequentEntriesPage")
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task(id: store.ledger.ledgerRevision) { await refresh() }
    }

    private var header: some View {
        ZStack {
            Text("常用").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button { if let drawerDismiss, inSheet { drawerDismiss() } else { dismiss() } } label: {
                    DSIconView(icon: inSheet ? .close : .back, size: HomeSpec.navIcon, color: DS.Color.ink)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                        .contentShape(Rectangle())
                }
                .dsPressStyle()
                .accessibilityLabel(inSheet ? "关闭" : "返回")
                .accessibilityIdentifier(inSheet ? "closeFrequentEntries" : "BackButton")
                Spacer(minLength: .zero)
                Button { openNew() } label: {
                    DSIconView(icon: .add, size: HomeSpec.navIcon, color: DS.Color.accentInk)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                        .contentShape(Rectangle())
                }
                .dsPressStyle()
                .accessibilityLabel("新建常用")
                .accessibilityIdentifier("addFrequentButton")
            }
        }
        .padding(.horizontal, DS.Space.s12)
        .padding(.top, inSheet ? DS.Space.s16 : .zero)
        .frame(minHeight: DS.Size.tapMin)
    }

    private var emptyBody: some View {
        VStack(alignment: .leading, spacing: DS.Space.s16) {
            Text("0 项").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink3)
            DSButton("新建常用", kind: .secondary) { openNew() }
                .accessibilityIdentifier("addFrequentEmptyButton")
            Spacer(minLength: .zero)
        }
        .dsFillWidth()
        .padding(.horizontal, DS.Space.s20)
        .padding(.top, DS.Space.s28)
    }

    private var listBody: some View {
        let accountsByID = Dictionary(uniqueKeysWithValues: store.ledger.accounts.map { ($0.id, $0) })
        let expenseByName = Dictionary(
            store.ledger.current.categories.filter { !$0.income }.map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let incomeByName = Dictionary(
            store.ledger.current.categories.filter(\.income).map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return List {
            Color.clear.frame(height: DS.Space.s12).dsPlainRow()
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                frequentRow(item, index: index, expenseByName: expenseByName, incomeByName: incomeByName, accountsByID: accountsByID)
            }
            .onMove { from, to in reorder(from: from, to: to) }
            Color.clear.frame(height: DS.Space.s28).dsPlainRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, .zero)
        .sensoryFeedback(DSMotion.Haptic.toggle, trigger: items.map(\.id))
    }

    /// One row, split out of `listBody` (and its label split again) so the type checker stays fast.
    private func frequentRow(_ item: EntryHistory.Repeat, index: Int,
                             expenseByName: [String: YubaiCore.Category],
                             incomeByName: [String: YubaiCore.Category],
                             accountsByID: [UUID: Account]) -> some View {
        let icon = rowIcon(for: item, expenseByName: expenseByName, incomeByName: incomeByName)
        let detail = rowDetail(for: item, accountsByID: accountsByID)
        let amountString = (item.nature == .income ? "+" : "") + Money.text(item.amount, currency: false)
        return Button { openEdit(item) } label: {
            rowLabel(item, index: index, icon: icon, detail: detail, amountString: amountString)
        }
        .buttonStyle(EntryTactileButtonStyle())
        .accessibilityLabel(item.purpose + "，" + detail + "，" + amountString)
        .accessibilityHint("点击编辑，左滑删除，按住拖动排序")
        .accessibilityIdentifier("frequentEntry_\(index)")
        .dsCardRow(first: index == 0, last: index == items.count - 1, inset: DS.Space.s20)
        .nativeSwipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { deleteItem(id: item.id, purpose: item.purpose) } label: {
                Label { Text("删除") } icon: { DS.Icon.delete.templateImage(size: HomeSpec.swipeIcon, scale: displayScale) }
            }.tint(DS.Color.warnStrong)
        }
        .accessibilityActions {
            if index > 0 { Button("上移") { moveItem(from: index, to: index - 1) } }
            if index + 1 < items.count { Button("下移") { moveItem(from: index, to: index + 2) } }
            Button("删除") { deleteItem(id: item.id, purpose: item.purpose) }
        }
    }

    private func rowLabel(_ item: EntryHistory.Repeat, index: Int, icon: DS.Icon, detail: String, amountString: String) -> some View {
        let amountColor: Color = item.nature == .income ? DS.Color.accentInk : (item.nature == .transfer ? DS.Color.ink2 : DS.Color.ink)
        return HStack(spacing: DS.Space.s12) {
            DSIconView(icon: icon, size: DS.Size.icon, color: DS.Color.iconQuiet)
            VStack(alignment: .leading, spacing: .zero) {
                Text(item.purpose).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1)
                Text(detail).dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3).lineLimit(1)
            }.dsFillWidth()
            Text(amountString)
                .dsText(DS.Font.nSpine).foregroundStyle(amountColor)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
            DSIconView(icon: .drag, size: HomeSpec.frequentDragIcon, color: DS.Color.chevron)
                .accessibilityHidden(true)
        }
        .padding(.leading, DS.Space.s16)
        .padding(.trailing, DS.Space.s12)
        .frame(minHeight: DS.Size.rowBill2)
        .overlay(alignment: .top) {
            if index > 0 {
                DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16)
            }
        }
        .contentShape(Rectangle())
    }

    private func rowIcon(for item: EntryHistory.Repeat,
                         expenseByName: [String: YubaiCore.Category],
                         incomeByName: [String: YubaiCore.Category]) -> DS.Icon {
        switch item.nature {
        case .transfer: return .transfer
        case .income:
            return incomeByName[item.category]?.entryIcon
                ?? DS.Icon(category: item.category, symbol: "", income: true)
        default:
            return expenseByName[item.category]?.entryIcon
                ?? DS.Icon(category: item.category, symbol: "", income: false)
        }
    }

    private func rowDetail(for item: EntryHistory.Repeat, accountsByID: [UUID: Account]) -> String {
        if item.nature == .transfer {
            let from = accountsByID[item.accountID]
            let to = item.otherAccountID.flatMap { accountsByID[$0] }
            let route = [from?.name, to?.name].compactMap { $0 }.joined(separator: " → ")
            if let from, let to, EntryHistory.repeatSupportsSavingsSide(from: from, to: to), item.savingsSide == .savings {
                let sideText = from.holdsCash ? "从存着" : "回存着"
                return route.isEmpty ? sideText : route + " · " + sideText
            }
            return route.isEmpty ? "转账" : route
        }
        let accountName = accountsByID[item.accountID]?.name
        return [Classification.displayCategory(item.category), item.subcategory, accountName]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func openNew() {
        let defaultCategory = expenseCategories.first?.name ?? Classification.pendingCategory
        let defaultAccountID = ManualBookkeeping.defaultAccount(in: store.ledger.current)?.id ?? usableAccounts.first?.id
        let secondAccountID = usableAccounts.first { $0.id != defaultAccountID }?.id
        editorDraft = FrequentDraft(editingID: nil, nature: .expense, purpose: "", amountText: "",
                                    category: defaultCategory, subcategory: nil,
                                    accountID: defaultAccountID, otherAccountID: secondAccountID, savingsSide: .spendable)
    }

    private func openEdit(_ item: EntryHistory.Repeat) {
        let nature: Nature = [.expense, .income, .transfer].contains(item.nature) ? item.nature : .expense
        let validAccount = usableAccounts.contains { $0.id == item.accountID }
            ? item.accountID
            : (ManualBookkeeping.defaultAccount(in: store.ledger.current, nature: nature)?.id ?? usableAccounts.first?.id)
        let validOther: UUID? = if nature == .transfer {
            item.otherAccountID.flatMap { id in usableAccounts.contains { $0.id == id && id != validAccount } ? id : nil }
                ?? usableAccounts.first { $0.id != validAccount }?.id
        } else {
            usableAccounts.first { $0.id != validAccount }?.id
        }
        let pool = nature == .income ? incomeCategories : expenseCategories
        let validCategory = pool.contains { $0.name == item.category }
            ? item.category
            : (pool.first?.name ?? Classification.pendingCategory)
        let validSub = pool.first(where: { $0.name == validCategory })?
            .subcategories.contains(item.subcategory ?? "") == true ? item.subcategory : nil
        editorDraft = FrequentDraft(editingID: item.id, nature: nature, purpose: item.purpose,
                                    amountText: Money.input(item.amount),
                                    category: validCategory, subcategory: validSub,
                                    accountID: validAccount, otherAccountID: validOther,
                                    savingsSide: item.savingsSide ?? .spendable)
    }

    private func saveDraft(_ draft: FrequentDraft) -> Bool {
        let clean = draft.purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let cents = try? Money.parse(draft.amountText), cents > 0 else { return false }
        let now = store.ledger.financialNow
        let isTransfer = draft.nature == .transfer
        let otherID = isTransfer ? draft.otherAccountID : nil
        let side: SavingsSide? = isTransfer ? draft.savingsSide : nil
        if let editingID = draft.editingID {
            guard let accountID = draft.accountID else { return false }
            return store.update("编辑常用", entryMotion: false, toast: "已保存常用") {
                try EntryHistory.updateRepeat(id: editingID, purpose: clean, amount: cents, nature: draft.nature,
                                              category: isTransfer ? "内部移动" : draft.category,
                                              subcategory: isTransfer ? nil : draft.subcategory,
                                              accountID: accountID, otherAccountID: otherID, savingsSide: side,
                                              in: &$0)
            }
        }
        return store.update("添加常用", entryMotion: false, toast: "已添加常用「\(clean)」") {
            try EntryHistory.addRepeat(purpose: clean, amount: cents, nature: draft.nature,
                                       category: isTransfer ? "内部移动" : draft.category,
                                       subcategory: isTransfer ? nil : draft.subcategory,
                                       accountID: draft.accountID, otherAccountID: otherID, savingsSide: side,
                                       in: &$0, now: now)
        }
    }

    private func deleteItem(id: String, purpose: String) {
        _ = store.update("删除常用", entryMotion: false, toast: "已删常用「\(purpose)」") {
            try EntryHistory.removeRepeat(id: id, in: &$0)
        }
    }

    private func moveItem(from: Int, to: Int) {
        reorder(from: IndexSet(integer: from), to: to)
    }

    private func reorder(from: IndexSet, to: Int) {
        var moved = items
        moved.move(fromOffsets: from, toOffset: to)
        items = moved
        _ = store.update("常用排序", entryMotion: false, showToast: false) {
            try EntryHistory.reorder(moved, in: &$0)
        }
    }

    private func refresh() async {
        let ledger = store.ledger.current, now = store.ledger.financialNow, revision = store.ledger.ledgerRevision
        let result = await Task.detached(priority: .userInitiated) {
            (EntryHistory.repeats(in: ledger, now: now, limit: 1000),
             EntryHistory.suggestedRepeats(in: ledger, now: now, limit: 6))
        }.value
        guard !Task.isCancelled, store.ledger.ledgerRevision == revision else { return }
        items = result.0
        suggestions = result.1
    }
}

private struct FrequentDraft: Equatable {
    let token = UUID()
    let editingID: String?
    var nature: Nature
    var purpose: String
    var amountText: String
    var category: String
    var subcategory: String?
    var accountID: UUID?
    var otherAccountID: UUID?
    var savingsSide: SavingsSide
}

/// Self-drawn drawer for creating or editing a manual「常用」template across expense, income, and transfer.
private struct FrequentEntryEditorOverlay: View {
    let suggestions: [EntryHistory.Repeat]
    let expenseCategories: [YubaiCore.Category]
    let incomeCategories: [YubaiCore.Category]
    let accounts: [Account]
    let close: () -> Void
    let save: (FrequentDraft) -> Bool
    let delete: (String, String) -> Void

    @Environment(\.dsReduceMotion) private var reduced
    @State private var motion = EntrySheetMotion(settled: false)
    @State private var draft: FrequentDraft

    init(initial: FrequentDraft, suggestions: [EntryHistory.Repeat],
         expenseCategories: [YubaiCore.Category], incomeCategories: [YubaiCore.Category],
         accounts: [Account],
         close: @escaping () -> Void,
         save: @escaping (FrequentDraft) -> Bool,
         delete: @escaping (String, String) -> Void) {
        self.suggestions = suggestions
        self.expenseCategories = expenseCategories
        self.incomeCategories = incomeCategories
        self.accounts = accounts
        self.close = close
        self.save = save
        self.delete = delete
        _draft = State(initialValue: initial)
    }

    private var isEditing: Bool { draft.editingID != nil }
    private var activeCategories: [YubaiCore.Category] {
        draft.nature == .income ? incomeCategories : expenseCategories
    }
    private var selectedCategoryObject: YubaiCore.Category? {
        activeCategories.first { $0.name == draft.category }
    }
    private var sourceAccount: Account? { accounts.first { $0.id == draft.accountID } }
    private var destinationAccount: Account? { accounts.first { $0.id == draft.otherAccountID } }
    private var showsSavingsSide: Bool {
        guard draft.nature == .transfer, let src = sourceAccount, let dst = destinationAccount else { return false }
        return EntryHistory.repeatSupportsSavingsSide(from: src, to: dst)
    }
    private var isInvestBuy: Bool { sourceAccount?.holdsCash == true && destinationAccount?.kind == .investment }
    private var canSave: Bool {
        let clean = draft.purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100, !clean.contains(where: { $0.isNewline }),
              let cents = try? Money.parse(draft.amountText), (1...Money.limit).contains(cents) else { return false }
        if draft.nature == .transfer {
            return draft.accountID != nil && draft.otherAccountID != nil && draft.accountID != draft.otherAccountID
        }
        return !isEditing || draft.accountID != nil
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                EntryScrimView(motion: motion, color: DS.Color.scrim, close: dismissDrawer).ignoresSafeArea()
                VStack(spacing: .zero) {
                    VStack(spacing: .zero) {
                        EntryGrabber()
                        HStack {
                            Button(action: dismissDrawer) {
                                DSIconView(icon: .close, size: DS.Size.icon, color: DS.Color.ink3)
                                    .frame(width: DS.Size.tapMin, height: DS.Size.tapMin).contentShape(Rectangle())
                            }.dsPressStyle().accessibilityLabel("关闭").accessibilityIdentifier("closeFrequentEditor")
                            Spacer(minLength: .zero)
                            Text(isEditing ? "编辑常用" : "新建常用")
                                .dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: .zero)
                            Button(action: commit) {
                                Text(isEditing ? "保存" : "加上")
                                    .dsText(DS.Font.tLabelStrong)
                                    .foregroundStyle(DS.Color.accentInk)
                                    .opacity(canSave ? 1 : DSInteraction.reducedPressOpacity)
                                    .padding(.horizontal, DS.Space.s8)
                                    .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin)
                                    .contentShape(Rectangle())
                            }
                            .dsPressStyle()
                            .disabled(!canSave)
                            .accessibilityIdentifier("saveFrequentEntry")
                        }
                        .padding(.horizontal, DS.Space.s12)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                        .onChanged { motion.drag($0) }
                        .onEnded { motion.release($0, reduced: reduced, onClose: close) })

                    ScrollView {
                        VStack(alignment: .leading, spacing: DS.Space.s16) {
                            natureSegment
                            if !isEditing && !suggestions.isEmpty {
                                suggestionsSection
                            }
                            purposeAndAmountCard
                            if draft.nature != .transfer && !activeCategories.isEmpty {
                                categorySection
                            }
                            if !accounts.isEmpty {
                                if draft.nature == .transfer {
                                    transferAccountsSection
                                } else {
                                    accountCard(title: draft.nature == .income ? "收款账户" : "账户",
                                                selectedID: draft.accountID, excludedID: nil,
                                                identifierPrefix: "frequentAccount_") { id in
                                        draft.accountID = id
                                    }
                                }
                            }
                            if let editingID = draft.editingID {
                                Button {
                                    motion.close(reduced: reduced) { delete(editingID, draft.purpose) }
                                } label: {
                                    Text("删除常用").dsText(DS.Font.tBody).fontWeight(.semibold)
                                        .foregroundStyle(DS.Color.warnStrong)
                                        .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
                                        .dsPill(DS.Color.warnSoft)
                                        .contentShape(Capsule(style: .continuous))
                                }
                                .dsPressStyle()
                                .accessibilityIdentifier("deleteFrequentInEditor")
                            }
                        }
                        .padding(.horizontal, DS.Space.s20)
                        .padding(.top, DS.Space.s8)
                        .padding(.bottom, max(DS.Space.s20, geo.safeAreaInsets.bottom + DS.Space.s12))
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                }
                .frame(maxHeight: geo.size.height, alignment: .bottom)
                .fixedSize(horizontal: false, vertical: true)
                .background(DS.Color.bg)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous))
                .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: close, fill: DS.Color.bg))
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, dismissDrawer)
                .accessibilityIdentifier("frequentEditorSheet")
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    private var natureSegment: some View {
        DSSegmented(choices: [(Nature.expense, "支出"), (.income, "收入"), (.transfer, "转账")],
                    selection: Binding(get: { draft.nature }, set: { next in switchNature(next) }),
                    width: nil,
                    identifier: { "frequentNature_" + $0.rawValue })
    }

    private func switchNature(_ next: Nature) {
        guard next != draft.nature else { return }
        withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) {
            draft.nature = next
            if next == .transfer {
                if draft.accountID == nil { draft.accountID = accounts.first?.id }
                if draft.otherAccountID == nil || draft.otherAccountID == draft.accountID {
                    draft.otherAccountID = accounts.first { $0.id != draft.accountID }?.id
                }
            } else {
                let pool = next == .income ? incomeCategories : expenseCategories
                if !pool.contains(where: { $0.name == draft.category }) {
                    draft.category = pool.first?.name ?? Classification.pendingCategory
                    draft.subcategory = nil
                }
            }
        }
    }

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            Text("近 30 天常记").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
            ChipFlow {
                ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, item in
                    Button { applySuggestion(item) } label: {
                        HStack(spacing: DS.Space.s4) {
                            Text(item.purpose).dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink2).lineLimit(1)
                            Text((item.nature == .income ? "+" : "") + Money.text(item.amount, currency: false))
                                .dsText(DS.Font.tSub).monospacedDigit()
                                .foregroundStyle(item.nature == .income ? DS.Color.accentInk : DS.Color.ink3)
                        }
                        .padding(.horizontal, DS.Space.s12)
                        .frame(minHeight: DS.Size.chipH)
                        .dsPill(DS.Color.surface)
                        .frame(minHeight: DS.Size.tapMin)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                    .accessibilityIdentifier("frequentSuggestion_\(index)")
                }
            }
        }
    }

    private var purposeAndAmountCard: some View {
        VStack(spacing: .zero) {
            HStack(spacing: DS.Space.s8) {
                Text("用途").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink3)
                    .frame(width: HomeSpec.frequentLabelWidth, alignment: .leading)
                DSInlineTextField(title: "写用途", text: $draft.purpose, autoFocus: false, embedded: true, font: DS.Font.tBody) {}
                    .submitLabel(.next)
                    .accessibilityIdentifier("frequentEntryPurpose")
            }
            .padding(.horizontal, DS.Space.s16)
            .frame(minHeight: DS.Size.rowBill)
            DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16)
            HStack(spacing: DS.Space.s8) {
                Text("金额").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink3)
                    .frame(width: HomeSpec.frequentLabelWidth, alignment: .leading)
                DSFormTextField(label: "金额", prompt: "0.00", text: $draft.amountText, font: DS.Font.nSpine,
                                amount: true, identifier: "frequentEntryAmount")
            }
            .padding(.horizontal, DS.Space.s16)
            .frame(minHeight: DS.Size.rowBill)
        }
        .dsSurface(DS.Color.raised, radius: DS.Radius.m)
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            Text("分类").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Space.s8) {
                    ForEach(activeCategories) { category in
                        let selected = draft.category == category.name
                        Button {
                            draft.category = category.name
                            draft.subcategory = nil
                        } label: {
                            Text(category.name).dsText(DS.Font.tPill)
                                .fontWeight(selected ? .semibold : .regular)
                                .foregroundStyle(selected ? DS.Color.accentInk : DS.Color.ink2)
                                .padding(.horizontal, DS.Space.s12)
                                .frame(minHeight: DS.Size.chipH)
                                .dsPill(selected ? DS.Color.accentSoft : DS.Color.surface)
                                .frame(minHeight: DS.Size.tapMin)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("frequentCat_" + category.name)
                    }
                }
            }
            if let subs = selectedCategoryObject?.subcategories, !subs.isEmpty {
                ChipFlow {
                    ForEach(subs, id: \.self) { sub in
                        let selected = draft.subcategory == sub
                        Button {
                            draft.subcategory = selected ? nil : sub
                        } label: {
                            Text(sub).dsText(DS.Font.tCaption)
                                .fontWeight(selected ? .semibold : .regular)
                                .foregroundStyle(selected ? DS.Color.accentInk : DS.Color.ink2)
                                .padding(.horizontal, DS.Space.s12)
                                .frame(minHeight: DS.Size.chipH)
                                .dsPill(selected ? DS.Color.accentSoft : DS.Color.surface)
                                .frame(minHeight: DS.Size.tapMin)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("frequentSub_" + sub)
                    }
                }
            }
        }
    }

    private var transferAccountsSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.s16) {
            accountCard(title: "从", selectedID: draft.accountID, excludedID: nil, identifierPrefix: "frequentFrom_") { id in
                draft.accountID = id
                if draft.otherAccountID == id {
                    draft.otherAccountID = accounts.first { $0.id != id }?.id
                }
            }
            accountCard(title: "到", selectedID: draft.otherAccountID, excludedID: draft.accountID, identifierPrefix: "frequentTo_") { id in
                draft.otherAccountID = id
            }
            if showsSavingsSide {
                VStack(alignment: .leading, spacing: DS.Space.s8) {
                    Text(isInvestBuy ? "资金来源" : "回到哪里").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                    DSSegmented(choices: [(SavingsSide.spendable, isInvestBuy ? "从还能花" : "回还能花"),
                                          (.savings, isInvestBuy ? "从存着" : "回存着")],
                                selection: $draft.savingsSide,
                                width: nil,
                                identifier: { "frequentSide_" + $0.rawValue })
                }
            }
        }
    }

    private func accountCard(title: String, selectedID: UUID?, excludedID: UUID?,
                             identifierPrefix: String, onSelect: @escaping (UUID) -> Void) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            Text(title).dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
            ChipFlow {
                ForEach(accounts.filter { $0.id != excludedID }) { account in
                    let selected = selectedID == account.id
                    Button { onSelect(account.id) } label: {
                        Text(account.name).dsText(DS.Font.tCaption)
                            .fontWeight(selected ? .semibold : .regular)
                            .foregroundStyle(selected ? DS.Color.accentInk : DS.Color.ink2)
                            .padding(.horizontal, DS.Space.s12)
                            .frame(minHeight: DS.Size.chipH)
                            .dsPill(selected ? DS.Color.accentSoft : DS.Color.surface)
                            .frame(minHeight: DS.Size.tapMin)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier(identifierPrefix + account.name)
                }
            }
        }
    }

    private func applySuggestion(_ item: EntryHistory.Repeat) {
        withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) {
            draft.nature = [.expense, .income, .transfer].contains(item.nature) ? item.nature : .expense
            draft.purpose = item.purpose
            draft.amountText = Money.input(item.amount)
            let pool = draft.nature == .income ? incomeCategories : expenseCategories
            if draft.nature != .transfer, pool.contains(where: { $0.name == item.category }) {
                draft.category = item.category
                let validSubs = pool.first(where: { $0.name == item.category })?.subcategories ?? []
                draft.subcategory = item.subcategory.flatMap { validSubs.contains($0) ? $0 : nil }
            }
            if accounts.contains(where: { $0.id == item.accountID }) {
                draft.accountID = item.accountID
            }
            if draft.nature == .transfer {
                if let other = item.otherAccountID, accounts.contains(where: { $0.id == other && other != draft.accountID }) {
                    draft.otherAccountID = other
                } else if draft.otherAccountID == nil || draft.otherAccountID == draft.accountID {
                    draft.otherAccountID = accounts.first { $0.id != draft.accountID }?.id
                }
                draft.savingsSide = item.savingsSide ?? .spendable
            }
        }
    }

    private func dismissDrawer() {
        motion.close(reduced: reduced, onClose: close)
    }

    private func commit() {
        guard !motion.closing, save(draft) else { return }
        motion.close(reduced: reduced, sealed: true, onClose: close)
    }
}
