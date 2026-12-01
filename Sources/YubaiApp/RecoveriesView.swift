import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Canvas Q-Recover 待收回：借出（按人）、待报销、待 AA 一个列表，按最早未收日期排序。
/// 点一行打开半屏卡：借出、报销「记下」，AA 每人「收到了」。
struct RecoveriesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var openID: UUID?

    var body: some View {
        let now = store.ledger.financialNow
        let pending = store.ledger.pendingRecoveries
        let hidden = store.ledger.preferences.hideAmounts
        VStack(spacing: .zero) {
            OverviewNavigationBar(title: "待收回")
            ScrollView {
                VStack(alignment: .leading, spacing: .zero) {
                    Text(OverviewDisplay.money(pending.total, hidden: hidden)).dsText(DS.Font.nHero)
                        .foregroundStyle(DS.Color.ink).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        .contentTransition(reduced ? .identity : .numericText())
                        .accessibilityLabel(hidden ? "金额已隐藏" : OverviewDisplay.money(pending.total, hidden: false))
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
                        list(pending.items, now: now, hidden: hidden).padding(.top, OverviewSpec.recoveryListTop)
                    }
                }
                .padding(.top, OverviewSpec.drillTop)
                .padding(.horizontal, DS.Space.s20).padding(.bottom, DS.Space.s20)
            }
        }
        .background(DS.Color.bg.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recoveriesPage")
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .dsSheet(isPresented: Binding(get: { openID != nil }, set: { if !$0 { openID = nil } })) {
            if let item = pending.items.first(where: { $0.id == openID }) {
                RecoveryCard(item: item, close: { openID = nil })
            }
        }
    }

    private func list(_ items: [PendingRecoveries.Item], now: Date, hidden: Bool) -> some View {
        VStack(spacing: .zero) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let text = RecoveryText(item)
                let amount = Text(OverviewDisplay.money(item.outstanding, hidden: hidden)).dsText(DS.Font.tLabelStrong)
                    .monospacedDigit().foregroundStyle(DS.Color.ink)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).layoutPriority(1)
                    .contentTransition(reduced ? .identity : .numericText())
                Button { openID = item.id } label: {
                    HStack(spacing: DS.Space.s12) {
                        DSIconView(icon: text.icon, size: DS.Size.icon, color: DS.Color.iconQuiet)
                        VStack(alignment: .leading, spacing: .zero) {
                            Text(text.title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            Text(text.detail).dsText(DS.Font.tCaption).monospacedDigit()
                                .foregroundStyle(text.overdue ? DS.Color.warnInk : DS.Color.ink3)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            // Large type: the amount goes under the words, so the date never truncates.
                            if typeSize.isAccessibilitySize { amount }
                        }.dsFillWidth()
                        if !typeSize.isAccessibilitySize { amount }
                        DSIconView(icon: .chevron, size: DS.Space.s16, color: DS.Color.chevron)
                    }
                    .padding(.vertical, HomeSpec.gap6)
                    .frame(minHeight: OverviewSpec.recoveryRowHeight)
                    .overlay(alignment: .bottom) {
                        if index < items.count - 1 {
                            DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Size.icon + DS.Space.s12)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .dsPressStyle()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text.title + "，" + text.detail + "，" + (hidden ? "金额已隐藏" : Money.text(item.outstanding, currency: false) + " 元"))
                .accessibilityIdentifier("recovery_" + text.title)
                .transition(.opacity.animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity)))
            }
        }
        .padding(.horizontal, DS.Space.s16)
        .dsSurface(DS.Color.raised, radius: DS.Radius.m)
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
            title = entry.displayTitle
            detail = (recovery.kind == .split ? "待 AA" : "待报销") + " · " + Dates.monthDay(item.date) + days
            icon = recovery.kind == .split ? .split : .reimburse
        }
        self.overdue = overdue
    }
}

/// Canvas Q-Recover 半屏卡：借出可只收一部分，选收回账户；报销整笔记下；AA 每人一行「收到了」。
private struct RecoveryCard: View {
    let item: PendingRecoveries.Item
    let close: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @State private var amountText = ""
    @State private var accountID: UUID?

    var body: some View {
        let text = RecoveryText(item)
        DSSheet(title: text.title) {
            switch item.source {
            case .bill(let entry, let recovery) where recovery.kind == .split && !recovery.people.isEmpty:
                people(entry, recovery: recovery)
            default:
                amountForm
            }
        }
        .onAppear { accountID = defaultAccount?.id }
    }

    private var hidden: Bool { store.ledger.preferences.hideAmounts }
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
        guard isLoan, !amountText.trimmingCharacters(in: .whitespaces).isEmpty else { return item.outstanding }
        guard let cents = try? Money.parse(amountText), (1...item.outstanding).contains(cents) else { return nil }
        return cents
    }

    @ViewBuilder private var amountForm: some View {
        VStack(spacing: DS.Space.s12) {
            Group {
                if isLoan {
                    // Empty means the whole amount, shown as the prompt; typing replaces it.
                    // Hidden amounts mask only what is owed; a part can still be typed.
                    DSInlineTextField(title: HomeDisplay.money(item.outstanding, hidden: hidden), text: $amountText,
                                      decimal: true, autoFocus: false, embedded: true, font: DS.Font.nHero)
                        .multilineTextAlignment(.center)
                        .accessibilityLabel("收回金额")
                        .accessibilityValue(hidden && amountText.isEmpty ? "金额已隐藏" : Money.text(amount ?? item.outstanding, currency: false))
                        .accessibilityIdentifier("recoveryAmount")
                } else {
                    Text(HomeDisplay.money(item.outstanding, hidden: hidden))
                        .accessibilityIdentifier("recoveryAmount")
                }
            }
            .dsText(DS.Font.nHero).foregroundStyle(amount == nil ? DS.Color.warnInk : DS.Color.ink)
            .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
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
            DSButton("记下", enabled: amount != nil && accountID != nil) { receive(participant: nil) }
                .padding(.top, DS.Space.s12)
                .accessibilityIdentifier("recoverySave")
        }
        .padding(.bottom, DS.Space.s20)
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
        let waiting = recovery.people.filter { $0.receipt == nil }
        return VStack(spacing: .zero) {
            ForEach(Array(waiting.enumerated()), id: \.element.id) { index, person in
                HStack(spacing: DS.Space.s12) {
                    Text(person.participant.name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1).dsFillWidth()
                    Text(HomeDisplay.money(person.participant.amount, hidden: hidden)).dsText(DS.Font.tBody)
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
        .padding(.bottom, DS.Space.s20)
    }

    private func receive(participant: EntryRecovery.Person?) {
        let now = store.ledger.financialNow
        let account = accountID ?? defaultAccount?.id
        guard let account, let cents = participant.map({ min($0.participant.amount, item.outstanding) }) ?? amount else { return }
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
