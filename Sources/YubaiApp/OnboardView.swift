import SwiftUI
import YubaiCore
import YubaiDesignSystem

struct OnboardingAccount: Identifiable, Equatable {
    var id = UUID()
    var type: AccountType
    var name: String
    /// Typed as a positive number; a credit card's is the amount owed.
    var amount: Int64?
    var selected: Bool
}

/// What first open collects before the one save.
@MainActor @Observable final class OnboardingDraft {
    var step = 1
    var day = Payday.defaultDay
    var takeHomePad = EntryKeypad()
    var savingPad = EntryKeypad()
    var takeHome: Int64 {
        get { takeHomePad.amount ?? 0 }
        set { takeHomePad = newValue > 0 ? EntryKeypad(amount: newValue) : EntryKeypad() }
    }
    var saving: Int64 {
        get { savingPad.amount ?? 0 }
        set { savingPad = newValue > 0 ? EntryKeypad(amount: newValue) : EntryKeypad() }
    }
    var focusSaving = false
    /// M42: shut while one step crossfades into the next.
    let gate = CrossfadeGate()
    var editing: UUID?
    var accounts: [OnboardingAccount] = [
        .init(type: .debit, name: "储蓄卡", selected: false), .init(type: .alipay, name: "支付宝", selected: false),
        .init(type: .wechat, name: "微信零钱", selected: false), .init(type: .credit, name: "信用卡", selected: false),
        .init(type: .cash, name: "现金", selected: false),
    ]

    func upsert(_ account: OnboardingAccount) {
        if let editing, let index = accounts.firstIndex(where: { $0.id == editing }) {
            accounts[index].type = account.type; accounts[index].name = account.name
            accounts[index].amount = account.amount; accounts[index].selected = true
        } else {
            accounts.append(account)
        }
        editing = nil
    }

    /// Every other card's name, picked or not: picking one later must not collide (产品问题 · 批次 B3).
    func names(except id: UUID?) -> [String] {
        accounts.filter { $0.id != id }.map(\.name)
    }

    var accountDrafts: [Accounts.Draft] {
        accounts.filter(\.selected).map {
            Accounts.Draft(name: $0.name, kind: $0.type.kind, balance: ($0.type == .credit ? -1 : 1) * ($0.amount ?? 0))
        }
    }

    var liquidCash: Int64 {
        accounts.filter { $0.selected && $0.type.kind != .credit && $0.type.kind != .investment }.reduce(0) { $0 + ($1.amount ?? 0) }
    }

    var creditDebt: Int64 {
        accounts.filter { $0.selected && $0.type.kind == .credit }.reduce(0) { $0 + max(0, $1.amount ?? 0) }
    }

    /// 流动现金 − 信用欠款 (used for cold-start first-cycle saving trigger).
    var netLiquidCash: Int64 {
        Onboarding.netLiquidCash(for: accountDrafts)
    }

    var needsFirstCycleSavingChoice: Bool {
        Onboarding.needsFirstCycleSavingChoice(accounts: accountDrafts, saving: saving)
    }
    /// Default to「下次发薪开始」when cold-start first-cycle choice is triggered.
    var startSavingNextCycle = true
}

/// 首次打开: payday, 先攒, accounts. One save at the end, then home.
struct OnboardView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        let _ = SettingsRenderCounts.hit("onboardBody")
        let draft = store.navigation.onboarding
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: .zero) {
                topBar(step: draft.step)
                Text(["哪天发工资？", "每月先攒多少？", "钱都放在哪？"][max(0, min(2, draft.step - 1))])
                    .dsText(SettingsSpec.onboardTitle).foregroundStyle(DS.Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, SettingsSpec.titleSide).padding(.top, DS.Space.s20)
                    .contentTransition(.opacity)
                // M42: in place, no slide — the leaving and the coming step share one spot while they crossfade.
                ZStack(alignment: .topLeading) {
                    Group {
                        switch draft.step {
                        case 1: OnboardPayday(draft: draft, now: store.ledger.financialNow)
                        case 2: OnboardSaving(draft: draft)
                        default: OnboardAccounts(draft: draft)
                        }
                    }
                    .id(draft.step)
                    .transition(AnyTransition.opacity.passingTouchesWhenLeaving
                        .animation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity)))
                }
                Spacer(minLength: .zero)
            }
            VStack(spacing: .zero) {
                if draft.step == 3 && draft.needsFirstCycleSavingChoice {
                    VStack(alignment: .leading, spacing: DS.Space.s8) {
                        Text("首期先攒 " + SettingsDisplay.cny(draft.saving))
                            .dsText(DS.Font.tSubStrong).monospacedDigit().foregroundStyle(DS.Color.ink2)
                        DSSegmented(
                            choices: [(true, "下次发薪开始"), (false, "本周期立即生效")],
                            selection: Binding(get: { draft.startSavingNextCycle }, set: { draft.startSavingNextCycle = $0 }),
                            width: nil,
                            identifier: { $0 ? "onboardStartNextPayday" : "onboardStartImmediate" }
                        )
                        .accessibilityIdentifier("onboardFirstCycleChoice")
                    }
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.top, DS.Space.s12)
                    .padding(.bottom, DS.Space.s12)
                    .background(DS.Color.bg)
                    .transition(.opacity.animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity)))
                }
                DSButton(draft.step == 3 ? "开始用余白" : "下一步", enabled: canContinue(draft)) { next(draft) }
                    .accessibilityIdentifier("onboardNext")
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.bottom, draft.step == 2 ? OverviewSpec.valuationApplyTop : SettingsSpec.buttonBottom)
                if draft.step == 2 {
                    DSKeypad(onKey: { press($0, draft) }, variant: .digits)
                        .frame(height: OverviewSpec.valuationTrayHeight, alignment: .top)
                        .background(DS.Color.tray)
                }
            }
            .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: draft.needsFirstCycleSavingChoice)
        }
        // M42: the whole new step, its keypad included, takes no input of any kind while the steps crossfade.
        .modifier(CrossfadeGated(gate: draft.gate, disables: true))
        .ignoresSafeArea(.container, edges: .bottom)
        .background(DS.Color.bg.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboardScene")
    }

    private func topBar(step: Int) -> some View {
        HStack(spacing: DS.Space.s12) {
            if step > 1 {
                Button { back() } label: {
                    DSIconView(icon: .back, size: HomeSpec.navIcon, color: DS.Color.ink)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin).contentShape(Rectangle())
                }
                .dsPressStyle().accessibilityLabel("上一步").accessibilityIdentifier("onboardBack")
            } else {
                Color.clear.frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
            }
            HStack(spacing: SettingsSpec.progressGap) {
                ForEach(1...3, id: \.self) { index in
                    Capsule(style: .continuous).fill(index <= step ? DS.Color.accent : DS.Color.track).frame(height: SettingsSpec.progressHeight)
                }
            }
            .animation(DSMotion.animation(.control, reduceMotion: reduced), value: step)
            .padding(.trailing, SettingsSpec.progressTrailing)
            .accessibilityElement(children: .ignore).accessibilityLabel("第 \(step) 步，共 3 步")
        }
        .padding(.horizontal, DS.Space.s8).frame(height: DS.Size.tapMin)
    }

    private func canContinue(_ draft: OnboardingDraft) -> Bool {
        switch draft.step {
        case 2: draft.saving <= draft.takeHome || draft.takeHome == 0
        default: true
        }
    }

    private func next(_ draft: OnboardingDraft) {
        guard draft.gate.isOpen else { return }
        guard draft.step == 3 else { move(to: draft.step + 1, draft); return }
        guard store.settingsFixture == nil else { return }
        let accounts = draft.accountDrafts
        let day = draft.day, takeHome = draft.takeHome, saving = draft.saving, now = store.ledger.financialNow
        let skipFirst = draft.needsFirstCycleSavingChoice && draft.startSavingNextCycle
        _ = store.update("开始用余白", recordUndo: false, entryMotion: false, showToast: false) { ledger in
            try Onboarding.finish(day: day, takeHome: takeHome, saving: saving, accounts: accounts,
                                  startSavingNextCycle: skipFirst, in: &ledger, now: now)
        }
    }

    private func back() {
        let draft = store.navigation.onboarding
        guard draft.step > 1, draft.gate.isOpen else { return }
        move(to: draft.step - 1, draft)
    }

    private func move(to step: Int, _ draft: OnboardingDraft) {
        draft.gate.start()
        withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduced)) { draft.step = step }
    }

    private func press(_ key: String, _ draft: OnboardingDraft) {
        guard draft.gate.isOpen else { return }
        if draft.focusSaving { draft.savingPad.press(key) } else { draft.takeHomePad.press(key) }
    }
}

private struct OnboardPayday: View {
    let draft: OnboardingDraft
    let now: Date

    var body: some View {
        let cycle = CycleStart.cycle(day: draft.day, weekendShift: false, now: now)
        let total = Double(max(1, days(cycle.start, Dates.addDays(1, to: cycle.end))))
        let elapsed = Double(days(cycle.start, Dates.day(now)))
        // Counts today and the last day, like 首页 (SpendableBreakdown.daysLeft).
        let left = days(Dates.day(now), cycle.end) + 1
        VStack(spacing: .zero) {
            DSDayGrid(selection: draft.day, cellHeight: SettingsSpec.onboardDayCell, identifier: "onboardDay_") { day in
                if draft.gate.isOpen { draft.day = day }
            }
            VStack(spacing: .zero) {
                HStack(alignment: .firstTextBaseline) {
                    Text("第一个周期").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                    Spacer(minLength: DS.Space.s8)
                    Text(SettingsDisplay.range(cycle.start, cycle.end)).dsText(DS.Font.tTitle).monospacedDigit().foregroundStyle(DS.Color.ink)
                }
                GeometryReader { geometry in
                    Capsule(style: .continuous).fill(DS.Color.track)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(DS.Color.accent).frame(width: geometry.size.width * min(1, (elapsed + 1) / total))
                        }
                        .clipShape(Capsule(style: .continuous))
                }.frame(height: SettingsSpec.previewBar).padding(.top, DS.Space.s12)
                HStack {
                    Text(SettingsDisplay.monthDay(cycle.start))
                    Spacer(minLength: DS.Space.s4)
                    Text("今天 · 还剩 \(left) 天")
                    Spacer(minLength: DS.Space.s4)
                    Text(SettingsDisplay.monthDay(cycle.end))
                }.dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3).padding(.top, SettingsSpec.labelsTop)
            }
            .padding(DS.Space.s16)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous).strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.hairline) }
            .padding(.top, DS.Space.s28)
            .accessibilityElement(children: .combine).accessibilityIdentifier("onboardFirstCycle")
        }
        .padding(.horizontal, DS.Space.s20).padding(.top, SettingsSpec.titleSide)
    }

    private func days(_ from: Date, _ to: Date) -> Int { Dates.calendar.dateComponents([.day], from: Dates.day(from), to: Dates.day(to)).day ?? 0 }
}

private struct OnboardSaving: View {
    let draft: OnboardingDraft
    @Environment(AppStore.self) private var store

    var body: some View {
        let chips = SettingsSummary.savingChips(takeHome: draft.takeHome)
        let custom = draft.saving > 0 && !chips.contains(draft.saving)
        VStack(spacing: SettingsSpec.balanceTop) {
            Button { if draft.gate.isOpen { draft.focusSaving = false } } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text("每月到手").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2)
                    Spacer(minLength: DS.Space.s8)
                    Text(SettingsDisplay.typed(draft.focusSaving ? SettingsDisplay.inputMoney(draft.takeHome) : draft.takeHomePad.groupedText)).dsText(DS.Font.nSpineLg).foregroundStyle(DS.Color.ink)
                    if !draft.focusSaving { caret }
                }
                .padding(.horizontal, DS.Space.s16).frame(maxWidth: .infinity, minHeight: SettingsSpec.incomeBox)
                .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                        .strokeBorder(draft.focusSaving ? DS.Color.separator : DS.Color.accent, lineWidth: draft.focusSaving ? DS.Stroke.hairline : SettingsSpec.savingBorder)
                }
                .contentShape(Rectangle())
            }.dsPressStyle().accessibilityIdentifier("onboardTakeHome")
            VStack(spacing: .zero) {
                HStack(alignment: .firstTextBaseline) {
                    Text("每月先攒").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.accentInk)
                    Spacer(minLength: DS.Space.s8)
                    Text(SettingsDisplay.typed(draft.focusSaving ? draft.savingPad.groupedText : SettingsDisplay.inputMoney(draft.saving))).dsText(DS.Font.nSpineLg).foregroundStyle(DS.Color.ink)
                        .accessibilityIdentifier("onboardSavingAmount")
                    if draft.focusSaving { caret }
                }
                if draft.takeHome > 0 {
                    DSSplitBar(share: Double(draft.saving) / Double(draft.takeHome)).padding(.top, SettingsSpec.chipsTop)
                    HStack {
                        Text("先攒 " + OverviewDisplay.share(draft.saving, of: draft.takeHome))
                        Spacer(minLength: DS.Space.s8)
                        Text("留给花 " + SettingsDisplay.cny(draft.takeHome - draft.saving))
                    }.dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3).padding(.top, SettingsSpec.labelsTop)
                }
                SettingsChips(chips: chips.map { .init(id: "\($0)", title: SettingsDisplay.cny($0), selected: $0 == draft.saving) }
                              + (custom ? [.init(id: "\(draft.saving)", title: SettingsDisplay.cny(draft.saving), selected: true)] : []),
                              outlined: true) { id in
                    guard draft.gate.isOpen else { return }
                    draft.saving = Int64(id) ?? 0; draft.focusSaving = true
                }
                    .padding(.top, SettingsSpec.chipsTop)
            }
            .padding(.horizontal, DS.Space.s16).padding(.vertical, SettingsSpec.amountVertical)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                    .strokeBorder(draft.focusSaving ? DS.Color.accent : DS.Color.separator, lineWidth: draft.focusSaving ? SettingsSpec.savingBorder : DS.Stroke.hairline)
            }
            .contentShape(Rectangle())
            .onTapGesture { if draft.gate.isOpen { draft.focusSaving = true } }
        }
        .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s20)
    }

    private var caret: some View {
        Capsule(style: .continuous).fill(DS.Color.accent).frame(width: SettingsSpec.markerWidth, height: SettingsSpec.caretHeight)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] }
            .accessibilityHidden(true)
    }
}

private struct OnboardAccounts: View {
    let draft: OnboardingDraft
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        // At accessibility sizes the tiles stack one per row: scroll, and keep the last clear of 开始用余白.
        ScrollView {
        VStack(spacing: .zero) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SettingsSpec.accountGap),
                                     count: dynamicType.isAccessibilitySize ? SettingsSpec.onboardColumnsLarge : SettingsSpec.onboardColumns),
                      spacing: SettingsSpec.accountGap) {
                ForEach(draft.accounts) { account in tile(account) }
                Button {
                    guard draft.gate.isOpen else { return }
                    draft.editing = nil
                    store.navigation.settingsSheet = .accountAdd(.debit, onboarding: true)
                } label: {
                    VStack(alignment: .leading, spacing: .zero) {
                        DSIconView(icon: .add, size: SettingsSpec.typeIcon, color: DS.Color.accentInk)
                        Spacer(minLength: .zero)
                        Text("其他账户").dsText(SettingsSpec.tileName).foregroundStyle(DS.Color.accentInk)
                    }
                    .padding(.horizontal, SettingsSpec.cardInset).padding(.vertical, DS.Space.s12)
                    .frame(maxWidth: .infinity, minHeight: SettingsSpec.accountTile, alignment: .leading)
                    .overlay {
                        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                            .strokeBorder(DS.Color.separator, style: StrokeStyle(lineWidth: DS.Stroke.focus, dash: SettingsSpec.dash))
                    }
                    .contentShape(Rectangle())
                }.dsPressStyle().accessibilityIdentifier("onboardOtherAccount")
            }
            HStack(alignment: .firstTextBaseline) {
                Text("流动现金").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                Spacer(minLength: DS.Space.s8)
                Text(SettingsDisplay.cny(draft.liquidCash, symbol: true)).dsText(OverviewSpec.saved).foregroundStyle(DS.Color.accentInk)
                    .contentTransition(.numericText(value: Double(draft.liquidCash)))
                    .accessibilityIdentifier("onboardLiquidCash")
            }
            .padding(.horizontal, DS.Space.s4).padding(.top, SettingsSpec.amountVertical)
            .overlay(alignment: .top) { DS.Color.ink.frame(height: DS.Stroke.hairline) }
            .padding(.top, DS.Space.s20)
            if draft.creditDebt > 0 {
                HStack(alignment: .firstTextBaseline) {
                    Text("扣信用欠款").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                    Spacer(minLength: DS.Space.s8)
                    Text(SettingsDisplay.cny(draft.netLiquidCash, symbol: true))
                        .dsText(DS.Font.tSubStrong).monospacedDigit().foregroundStyle(DS.Color.ink2)
                        .accessibilityIdentifier("onboardNetLiquidCash")
                }
                .padding(.horizontal, DS.Space.s4).padding(.top, DS.Space.s4)
            }
        }
        .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s20)
        .padding(.bottom, draft.needsFirstCycleSavingChoice ? SettingsSpec.onboardChoiceScrollClearance : SettingsSpec.onboardScrollClearance)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    /// First tap selects; the next opens the balance: a new one through 添加账户, a filled one to change it.
    private func tile(_ account: OnboardingAccount) -> some View {
        Button {
            guard draft.gate.isOpen else { return }
            if !account.selected, let index = draft.accounts.firstIndex(where: { $0.id == account.id }) {
                withAnimation(DSMotion.animation(.control, reduceMotion: reduced)) { draft.accounts[index].selected = true }
            } else if account.amount == nil {
                draft.editing = account.id
                store.navigation.settingsSheet = .accountAdd(account.type, onboarding: true)
            } else {
                store.navigation.settingsSheet = .onboardBalance(account.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: .zero) {
                DSIconView(icon: account.type.icon, size: SettingsSpec.typeIcon, color: account.selected ? DS.Color.accentInk : DS.Color.ink3)
                Spacer(minLength: .zero)
                Text(account.name).dsText(SettingsSpec.tileName).foregroundStyle(account.selected ? DS.Color.ink : DS.Color.ink2).lineLimit(1)
                if let amount = account.amount {
                    Text((account.type == .credit ? "欠 " : "") + SettingsDisplay.cny(amount))
                        .dsText(DS.Font.tSubStrong).monospacedDigit().foregroundStyle(DS.Color.ink).padding(.top, OverviewSpec.headingGap)
                }
            }
            .padding(.horizontal, SettingsSpec.cardInset).padding(.vertical, DS.Space.s12)
            .frame(maxWidth: .infinity, minHeight: SettingsSpec.accountTile, alignment: .leading)
            .background(account.selected ? DS.Color.raised : .clear, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(account.selected ? DS.Color.accent : DS.Color.separator, lineWidth: account.selected ? DS.Stroke.focus : DS.Stroke.hairline)
            }
            .overlay(alignment: .topTrailing) {
                if account.selected {
                    DSIconView(icon: .done, size: SettingsSpec.badgeIcon, color: DS.Color.onAccent)
                        .frame(width: SettingsSpec.badge, height: SettingsSpec.badge)
                        .background(DS.Color.accent, in: Circle())
                        .padding(DS.Space.s12)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .dsPressStyle()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(account.name)
        .accessibilityValue(account.amount.map { (account.type == .credit ? "欠款 " : "余额 ") + Self.spoken($0) + " 元" } ?? "")
        .accessibilityHint(account.amount == nil ? "" : "轻点两下修改")
        .accessibilityAddTraits(account.selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("onboardAccount_" + account.name)
    }
}

private extension OnboardAccounts {
    /// VoiceOver reads 12000 元, not 12,000.00.
    static func spoken(_ cents: Int64) -> String {
        cents % 100 == 0 ? "\(cents / 100)" : (Decimal(cents) / 100).formatted(.number.grouping(.never))
    }
}

/// 首次打开 · 改余额: a filled account's name and balance. 保存 keeps it; 不选了 drops the account
/// and its balance; the scrim or a pull down leaves it as it was.
struct OnboardBalanceSheet: View {
    let accountID: UUID
    @Environment(AppStore.self) private var store
    @State private var name = ""
    @State private var keypad = EntryKeypad()
    @State private var replace = true
    @State private var loaded = false
    @FocusState private var nameFocused: Bool
    @State private var problem: String?
    @State private var pulse = 0
    @AccessibilityFocusState private var nameA11yFocus: Bool

    var body: some View {
        let draft = store.navigation.onboarding
        let account = draft.accounts.first { $0.id == accountID }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let amount = keypad.amount ?? 0
        SettingsSheetFrame(title: account?.name ?? "", identifier: "onboardBalanceSheet",
                           action: SheetHeaderAction(title: "不选了", identifier: "onboardDeselect") { deselect() }) { close in
            VStack(spacing: .zero) {
                VStack(spacing: SettingsSpec.balanceTop) {
                    DSInlineTextField(title: "名称", text: $name, autoFocus: false, embedded: true)
                        .focused($nameFocused)
                        .accessibilityIdentifier("onboardBalanceName")
                        .accessibilityFocused($nameA11yFocus)
                        .padding(.horizontal, SettingsSpec.cardInset).frame(minHeight: SettingsSpec.balanceNameRow)
                        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                                .strokeBorder(nameFocused ? DS.Color.accent : DS.Color.separator, lineWidth: nameFocused ? DS.Stroke.focus : DS.Stroke.hairline)
                        }
                        .fieldProblem(problem, trigger: pulse)
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.s8) {
                        Text((account?.type ?? .debit).balanceLabel).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2)
                        Spacer(minLength: DS.Space.s8)
                        Text(SettingsDisplay.typed(replace ? SettingsDisplay.inputMoney(amount) : keypad.groupedText))
                            .dsText(SettingsSpec.balanceNumber).foregroundStyle(DS.Color.ink).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                            .padding(.horizontal, DS.Space.s4)
                            // Selected on open: the first digit replaces it, as in a text field.
                            .background(replace && !nameFocused ? DS.Color.accentSoft : .clear, in: .rect(cornerRadius: DS.Radius.xs, style: .continuous))
                            .accessibilityIdentifier("onboardBalanceAmount")
                    }
                    .padding(.horizontal, SettingsSpec.cardInset)
                    .frame(maxWidth: .infinity, minHeight: SettingsSpec.balanceBox)
                    .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                            .strokeBorder(nameFocused ? DS.Color.separator : DS.Color.accent, lineWidth: nameFocused ? DS.Stroke.hairline : DS.Stroke.focus)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { nameFocused = false }
                    .accessibilityElement(children: .combine)
                }.padding(.top, DS.Space.s4)
                DSButton("保存", enabled: problem == nil && !clean.isEmpty) { save(close) }.accessibilityIdentifier("onboardBalanceSave")
                    .opacity(problem == nil ? 1 : SettingsSpec.problemDimmed)
                    .padding(.top, OverviewSpec.valuationApplyTop)
            }.padding(.horizontal, DS.Space.s20).padding(.bottom, OverviewSpec.valuationApplyTop)
            if !nameFocused {
                DSKeypad(onKey: press, variant: .digits)
                    // At accessibility sizes the keys grow: the tray grows with them, as 记一笔's keypad does.
                    .frame(minHeight: OverviewSpec.valuationTrayHeight, alignment: .top)
                    .background(DS.Color.tray)
            }
        }
        .onChange(of: name) { _, _ in problem = nil }
        .onAppear {
            guard !loaded, let account else { return }
            loaded = true
            name = account.name; keypad = EntryKeypad(amount: account.amount ?? 0); replace = true
        }
    }

    private func press(_ key: String) {
        if replace { keypad.reset(); replace = false }
        keypad.press(key)
    }

    private func save(_ close: @escaping () -> Void) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = store.navigation.onboarding.accounts.firstIndex(where: { $0.id == accountID }) else { return }
        // Any other card may be picked and created with this one: a name it uses cannot be saved (B3 行内标注).
        if let found = AccountFormCheck.nameProblem(clean, among: store.navigation.onboarding.names(except: accountID)) {
            problem = found.message; pulse &+= 1; nameA11yFocus = true
            #if os(iOS)
            AccessibilityNotification.Announcement("名称，" + found.message).post()
            #endif
            return
        }
        store.navigation.onboarding.accounts[index].name = clean
        store.navigation.onboarding.accounts[index].amount = keypad.amount ?? 0
        close()
    }

    private func deselect() {
        guard let index = store.navigation.onboarding.accounts.firstIndex(where: { $0.id == accountID }) else { return }
        // 规格（产品审计画布 B2）：不选了即清掉余额，再选时重新填。
        store.navigation.onboarding.accounts[index].selected = false
        store.navigation.onboarding.accounts[index].amount = nil
    }
}
