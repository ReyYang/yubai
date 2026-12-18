import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Canvas Q-Recover 待收回：借出（按人）、待报销、待 AA 一个列表，按最早未收日期排序。
/// YHU-18: 点一行在原地展开（一次一行）：借出可只收一部分，金额用槽位里的 3×4 键盘；报销整笔收回；AA 每人「收到了」。
struct RecoveriesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var openID: UUID?
    @State private var typed = SlotAmount()

    var body: some View {
        let now = store.ledger.financialNow
        let pending = store.ledger.pendingRecoveries
        VStack(spacing: .zero) {
            OverviewNavigationBar(title: "待收回")
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: .zero) {
                    Text(OverviewDisplay.money(pending.total)).dsText(DS.Font.nHero)
                        .foregroundStyle(DS.Color.ink).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        .contentTransition(reduced ? .identity : .numericText())
                        .accessibilityLabel(OverviewDisplay.money(pending.total))
                        .accessibilityIdentifier("recoveriesTotal")
                    Text("\(pending.items.count.formatted()) 笔").dsText(DS.Font.tSub).monospacedDigit()
                        .foregroundStyle(DS.Color.ink3).padding(.top, DS.Space.s4)
                        .contentTransition(reduced ? .identity : .numericText())
                    if pending.items.isEmpty {
                        Text("都收回了").dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink3)
                            .frame(maxWidth: .infinity).padding(.top, OverviewSpec.recoveriesEmptyTop)
                            .transition(.opacity.animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity)))
                            .accessibilityIdentifier("recoveriesEmpty")
                    } else {
                        list(pending.items, now: now).padding(.top, OverviewSpec.recoveryListTop)
                    }
                }
                .padding(.top, OverviewSpec.drillTop)
                .padding(.horizontal, DS.Space.s20).padding(.bottom, DS.Space.s20)
            }
            .onChange(of: openID) { _, id in
                guard let id else { return }
                withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) { proxy.scrollTo(id, anchor: .bottom) }
            }
            }
        }
        .keypadSlot(active: openLoan) { typed.press($0) }
        .background(DS.Color.bg.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recoveriesPage")
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var openLoan: Bool {
        guard let openID, let item = store.ledger.pendingRecoveries.items.first(where: { $0.id == openID }) else { return false }
        if case .loan = item.source { return true }
        return false
    }

    private func toggle(_ item: PendingRecoveries.Item) {
        withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) {
            typed = SlotAmount(item.outstanding)
            openID = openID == item.id ? nil : item.id
        }
    }

    private func list(_ items: [PendingRecoveries.Item], now: Date) -> some View {
        VStack(spacing: .zero) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item, separator: index < items.count - 1)
            }
        }
        .padding(.horizontal, DS.Space.s16)
        .dsSurface(DS.Color.raised, radius: DS.Radius.m)
    }

    /// One row, split out of `list` (and its label split again) so the type checker stays fast.
    private func row(_ item: PendingRecoveries.Item, separator: Bool) -> some View {
        let text = RecoveryText(item)
        let open = openID == item.id
        return VStack(spacing: .zero) {
            Button { toggle(item) } label: { rowLabel(item, text: text, separator: separator && !open, open: open) }
                .dsPressStyle()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text.title + "，" + text.detail + "，" + Money.text(item.outstanding, currency: false) + " 元")
                .accessibilityValue(open ? "已展开" : "已收起")
                .accessibilityIdentifier("recovery_" + text.title)
            if open {
                RecoveryPanel(itemID: item.id, fallback: item, amount: $typed) { toggle(item) }
                    .padding(.bottom, DS.Space.s12)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, open ? DS.Space.s12 : .zero)
        .background(open ? DS.Color.surface : .clear, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
        .padding(.horizontal, open ? -DS.Space.s12 : .zero)
        .id(item.id)
        .transition(.opacity.animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity)))
    }

    private func amount(_ item: PendingRecoveries.Item) -> some View {
        Text(OverviewDisplay.money(item.outstanding)).dsText(DS.Font.tLabelStrong)
            .monospacedDigit().foregroundStyle(DS.Color.ink)
            .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).layoutPriority(1)
            .contentTransition(reduced ? .identity : .numericText())
    }

    private func rowLabel(_ item: PendingRecoveries.Item, text: RecoveryText, separator: Bool, open: Bool) -> some View {
        let large = typeSize.isAccessibilitySize
        return HStack(spacing: DS.Space.s12) {
            DSIconView(icon: text.icon, size: DS.Size.icon, color: DS.Color.iconQuiet)
            VStack(alignment: .leading, spacing: .zero) {
                Text(text.title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink)
                    .lineLimit(large ? nil : 1)
                Text(text.detail).dsText(DS.Font.tCaption).monospacedDigit()
                    .foregroundStyle(text.overdue ? DS.Color.warnInk : DS.Color.ink3)
                    .lineLimit(large ? nil : 1)
                // Large type: the amount goes under the words, so the date never truncates.
                if large { amount(item) }
            }.dsFillWidth()
            if !large { amount(item) }
            DSIconView(icon: .chevron, size: DS.Space.s16, color: open ? DS.Color.ink : DS.Color.chevron)
                .rotationEffect(.degrees(open ? 90 : 0))
                .animation(DSMotion.animation(.chevronRotate, reduceMotion: reduced), value: open)
        }
        .padding(.vertical, HomeSpec.gap6)
        .frame(minHeight: OverviewSpec.recoveryRowHeight)
        .overlay(alignment: .bottom) {
            if separator {
                DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Size.icon + DS.Space.s12)
            }
        }
        .contentShape(Rectangle())
    }
}

/// What one 待收回 row says: 借给小王 / 借出 · 10月18日 · 43 天; 打车 / 待报销 · 11月29日.
struct RecoveryText {
    let title: String
    let detail: String
    let icon: DS.Icon
    let overdue: Bool

    init(_ item: PendingRecoveries.Item) {
        let overdue = item.daysOutstanding > OverviewSpec.recoveryOverdueDays
        let days = overdue ? " · \(item.daysOutstanding) 天" : ""
        switch item.source {
        case .loan(let person):
            title = "借给" + person
            detail = "借出 · " + Dates.monthDay(item.date) + days
            icon = .acctReceivable
        case .bill(let entry, let recovery):
            title = entry.specificName()
            // Who still owes is what was entered: 待 AA · 小王、小李.
            let owing = recovery.people.filter(\.isPending).map(\.participant.name)
            let kind = recovery.kind == .split ? "待 AA" + (owing.isEmpty ? "" : " · " + owing.joined(separator: "、")) : "待报销"
            detail = kind + " · " + Dates.monthDay(item.date) + days
            icon = recovery.kind == .split ? .split : .reimburse
        }
        self.overdue = overdue
    }
}

/// The open row (YHU-18 K08): a loan's amount on the slot's keypad (empty = the whole sum), the account it comes
/// back to, and 收回; a reimbursement comes back whole; AA lists each person with 收到了.
private struct RecoveryPanel: View {
    let itemID: UUID
    let fallback: PendingRecoveries.Item
    @Binding var amountInput: SlotAmount
    let close: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @State private var accountID: UUID?

    init(itemID: UUID, fallback: PendingRecoveries.Item, amount: Binding<SlotAmount>, close: @escaping () -> Void) {
        self.itemID = itemID; self.fallback = fallback; self._amountInput = amount; self.close = close
    }

    private var item: PendingRecoveries.Item {
        store.ledger.pendingRecoveries.items.first(where: { $0.id == itemID }) ?? fallback
    }

    var body: some View {
        Group {
            switch item.source {
            case .bill(let entry, let recovery) where recovery.kind == .split && !recovery.people.isEmpty:
                people(entry, recovery: recovery)
            default:
                amountForm
            }
        }
        .onAppear { accountID = defaultAccount?.id }
    }

    private var isLoan: Bool { if case .loan = item.source { true } else { false } }
    private var cashAccounts: [Account] { store.ledger.current.visibleAccounts.filter { ($0.kind == .cash || $0.kind == .bank) && !$0.archived } }

    private var defaultAccount: Account? {
        if case .bill(let entry, _) = item.source,
           let account = EntryRecovery.defaultAccount(for: entry, in: store.ledger.current, now: store.ledger.financialNow),
           cashAccounts.contains(where: { $0.id == account.id }) { return account }
        let last = store.entry.lastEntryAccountID
        return cashAccounts.first { $0.id == last } ?? ManualBookkeeping.defaultAccount(in: store.ledger.current, nature: .income)
            .flatMap { account in cashAccounts.first { $0.id == account.id } } ?? cashAccounts.first
    }

    /// Only a loan can come back in part; a reimbursement comes back whole.
    private var amount: Int64? {
        guard isLoan else { return item.outstanding }
        guard let cents = amountInput.amount, (1...item.outstanding).contains(cents) else { return nil }
        return cents
    }

    @ViewBuilder private var amountForm: some View {
        VStack(spacing: DS.Space.s12) {
            Text(isLoan ? amountInput.text : Money.text(item.outstanding, currency: false))
                .dsText(DS.Font.nHero).foregroundStyle(amount == nil ? DS.Color.warnInk : DS.Color.ink)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .frame(maxWidth: .infinity, minHeight: OverviewSpec.recoveryAmountBox)
                .overlay {
                    if isLoan {
                        RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                            .strokeBorder(amount == nil ? DS.Color.warn : DS.Color.accent, lineWidth: DS.Stroke.focus)
                    }
                }
                .accessibilityLabel("收回金额")
                .accessibilityValue(Money.text(amount ?? item.outstanding, currency: false))
                .accessibilityIdentifier("recoveryAmount")
            if let account = cashAccounts.first(where: { $0.id == accountID }) {
                Menu {
                    Picker(selection: $accountID) {
                        ForEach(cashAccounts) { Text($0.name).tag(Optional($0.id)) }
                    } label: { EmptyView() }
                        .pickerStyle(.inline)
                } label: {
                    pill(account.name, icon: account.kind.icon)
                }
                .accessibilityLabel("收回到，" + account.name)
                .accessibilityIdentifier("recoveryAccount")
            }
            DSButton("收回", enabled: amount != nil && accountID != nil) { receive(participant: nil) }
                .accessibilityIdentifier("recoverySave")
        }
        .padding(.top, DS.Space.s4)
    }

    private func pill(_ title: String, icon: DS.Icon) -> some View {
        HStack(spacing: EntrySpec.gap) {
            icon.view(size: EntrySpec.pillIcon, color: DS.Color.ink2)
            Text(title).dsText(DS.Font.tPill).foregroundStyle(DS.Color.ink2).lineLimit(1)
        }
        .padding(.horizontal, EntrySpec.pillInset)
        .frame(minHeight: DS.Size.pillH)
        .dsPill(DS.Color.surface)
        .frame(minHeight: DS.Size.tapMin)
    }

    private func people(_ entry: Entry, recovery: EntryRecovery) -> some View {
        let waiting = recovery.people.filter(\.isPending)
        return VStack(spacing: .zero) {
            ForEach(Array(waiting.enumerated()), id: \.element.id) { index, person in
                HStack(spacing: DS.Space.s12) {
                    Text(person.participant.name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1).dsFillWidth()
                    Text(Money.text(person.outstanding, currency: false)).dsText(DS.Font.tBody)
                        .fontWeight(.semibold).monospacedDigit().foregroundStyle(DS.Color.ink).fixedSize()
                    Button { receive(participant: person) } label: {
                        Text("收到了").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.ink)
                            .padding(.horizontal, EntrySpec.pillInset).frame(minHeight: OverviewSpec.recoveryReceive)
                            .dsPill(DS.Color.surface).frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                    }
                    .dsPressStyle()
                    .accessibilityLabel(person.participant.name + " 收到了")
                    .accessibilityIdentifier("recoveryPerson_" + person.participant.name)
                }
                .padding(.leading, DS.Space.s16).padding(.trailing, DS.Space.s8)
                .frame(minHeight: OverviewSpec.recoveryPersonHeight)
                .overlay(alignment: .bottom) {
                    if index < waiting.count - 1 {
                        DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16)
                    }
                }
            }
        }
        .dsSurface(DS.Color.raised, radius: DS.Radius.m)
    }

    private func receive(participant: EntryRecovery.Person?) {
        let now = store.ledger.financialNow
        let account = accountID ?? defaultAccount?.id
        guard let account, let cents = participant.map({ min($0.outstanding, item.outstanding) }) ?? amount else { return }
        let receipt = "收回 " + Money.text(cents, currency: false)
        let saved = withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) {
            store.update("收回", showToast: false) { ledger in
                switch item.source {
                case .loan:
                    try LendingOperations.recover(cents, from: item.id, into: account, in: &ledger, now: now)
                case .bill(let entry, _):
                    try EntryRecovery.receive(originalID: entry.id, participantID: participant?.id, into: account, in: &ledger, now: now)
                }
            }
        }
        guard saved else { return }
        store.navigation.billUndo = nil
        store.navigation.toast = receipt
        store.navigation.toastDeadline = Date().addingTimeInterval(HomeSpec.undoBarSeconds)
        let left = participant == nil ? 0 : item.outstanding - cents
        if left <= 0 { close() }
    }
}
