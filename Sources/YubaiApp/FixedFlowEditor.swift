import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Which fixed flow the editor is open for: a new one, or `planID`.
struct FixedFlowEditorRequest: Equatable, Identifiable {
    let id = UUID()
    var planID: UUID?
    /// Written already: only the close spring is left, so a lock drops the request instead of keeping it.
    var saved = false
}

/// What 加固定收支 / 改固定收支 holds while open. An edit is unsaved while it differs from where it started.
struct FixedFlowForm: Equatable {
    var inflow = false
    var title = ""
    var amount = ""
    var frequency = Frequency.monthly
    /// 每月: the day picked on the 1–31 grid.
    var monthlyDay = 1
    /// 每年 and the others: the first date picked on the calendar.
    var firstDate = Dates.now
    var accountID: UUID?
    var category = FixedFlows.defaultExpenseCategory
    var autoPay = false
    var estimated = false
    var intoFixedSavings = false
    var installments: Int?

    var cents: Int64? { (try? Money.parse(amount)).flatMap { $0 > 0 ? $0 : nil } }
    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 更多 holds something other than its defaults: an edit opens with it expanded.
    var moreIsSet: Bool { autoPay || estimated || intoFixedSavings || installments != nil }

    /// What `FixedFlows.newPlan` gets. The view only displays dates; the rules are `FixedFlows`'.
    var draft: FixedFlowDraft? {
        guard !trimmedTitle.isEmpty, let cents else { return nil }
        return FixedFlowDraft(title: trimmedTitle, amount: cents, frequency: frequency,
                              monthlyDay: frequency == .monthly ? monthlyDay : nil, firstDate: firstDate, inflow: inflow,
                              category: category, accountID: accountID, installments: installments, autoPay: autoPay,
                              estimated: estimated, intoFixedSavings: inflow && intoFixedSavings)
    }
}

extension FixedFlowForm {
    /// The form for `planID`, or a new one. 每月's day is the plan's own (`monthlyDay`, else its due date's day),
    /// never the pending occurrence's, which a short month clamps.
    static func load(planID: UUID?, in ledger: Ledger, now: Date) -> FixedFlowForm {
        var form = FixedFlowForm()
        if let planID, let plan = ledger.plans.first(where: { $0.id == planID }),
           let edit = FixedFlows.edit(planID: planID, in: ledger, now: now) {
            form.inflow = edit.inflow
            form.title = edit.title
            form.amount = Money.input(edit.amount)
            form.frequency = edit.frequency
            form.monthlyDay = plan.monthlyDay ?? Dates.calendar.component(.day, from: plan.dueDate)
            form.firstDate = edit.date
            form.accountID = edit.accountID
            form.category = edit.category
            form.autoPay = edit.autoPay
            form.estimated = edit.estimated
            form.intoFixedSavings = edit.intoFixedSavings
            form.installments = edit.installments
        } else {
            form.monthlyDay = Dates.calendar.component(.day, from: now)
            form.firstDate = Dates.day(now)
            form.accountID = ManualBookkeeping.defaultAccount(in: ledger)?.id
        }
        return form
    }

    /// What saving writes, and the plan it writes; `change` is nil when an edit changes nothing.
    /// Dates go to `FixedFlows.update` only when the user moved them, so a rename keeps the schedule as it was.
    func saving(planID: UUID?, initial: FixedFlowForm, in ledger: Ledger, now: Date) throws -> (change: ChangeSet?, plan: Plan)? {
        guard let draft else { return nil }
        guard let planID else {
            let plan = FixedFlows.newPlan(draft, now: now)
            return (ChangeSet(source: "用户操作", reason: "加上固定收支", items: [.addPlan(plan)]), plan)
        }
        guard let old = ledger.plans.first(where: { $0.id == planID }) else { return nil }
        let monthly = frequency == .monthly
        let dayMoved = monthly && (initial.frequency != .monthly || monthlyDay != initial.monthlyDay)
        do {
            let change = try FixedFlows.update(planID: planID, title: draft.title, amount: draft.amount, frequency: frequency,
                                               date: monthly ? initial.firstDate : firstDate, accountID: draft.accountID,
                                               category: draft.category, installments: draft.installments, autoPay: draft.autoPay,
                                               estimated: draft.estimated, in: ledger, now: now,
                                               intoFixedSavings: draft.intoFixedSavings, monthlyDay: dayMoved ? monthlyDay : nil)
            let plan = change.items.lazy.compactMap { item -> Plan? in
                if case let .updatePlan(plan) = item { return plan }
                return nil
            }.first ?? old
            return (change, plan)
        } catch FixedFlowEditError.noChanges {
            return (nil, old)
        }
    }

    /// The salary 还能花 counts paydays from, with arrival confirmation on, is never paid automatically
    /// (`FixedFlows.autoSettle` skips it): judged on the ledger this form would save, not the one it opened on.
    func anchorLocked(planID: UUID?, initial: FixedFlowForm, in ledger: Ledger, now: Date) -> Bool {
        guard inflow, frequency == .monthly, ledger.paydayConfirmSince != nil else { return false }
        var probe = self; probe.autoPay = false
        guard let saved = try? probe.saving(planID: planID, initial: initial, in: ledger, now: now) else { return false }
        var preview = ledger
        if let index = preview.plans.firstIndex(where: { $0.id == saved.plan.id }) { preview.plans[index] = saved.plan }
        else { preview.plans.append(saved.plan) }
        return Finance.anchorPlan(in: preview, now: now)?.id == saved.plan.id
    }
}

/// The part of the form opened in place under its row.
enum FixedFlowExpansion: Equatable {
    case otherFrequency, day
}

private enum FixedFlowField: Hashable {
    case title, amount
}

/// 加固定收支 / 改固定收支 (canvas C1-Plan…): the self-drawn reveal sheet, 支出 / 收入 on top for a new one.
struct FixedFlowEditor: View {
    let store: AppStore
    let planID: UUID?
    let close: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var motion: EntrySheetMotion
    @State private var form: FixedFlowForm
    private let initial: FixedFlowForm
    @State private var moreOpen: Bool
    @State private var expansion: FixedFlowExpansion?
    @State private var pickingAccount = false
    @State private var categoryPicker: EntrySheetViewModel?
    @State private var confirmingDiscard = false
    @FocusState private var focus: FixedFlowField?

    init(store: AppStore, planID: UUID?, close: @escaping () -> Void) {
        self.store = store
        self.planID = planID
        self.close = close
        let fixture = RedrawFixture.current
        var start = FixedFlowForm.load(planID: planID, in: store.ledger.current, now: store.ledger.financialNow)
        if start.anchorLocked(planID: planID, initial: start, in: store.ledger.current, now: store.ledger.financialNow) { start.autoPay = false }
        initial = start
        var current = start
        fixture?.adjustPlanForm(&current)
        _form = State(initialValue: current)
        _moreOpen = State(initialValue: fixture?.planMoreOpen ?? (planID != nil && start.moreIsSet))
        _expansion = State(initialValue: fixture?.planExpansion)
        _confirmingDiscard = State(initialValue: fixture == .planDiscard)
        _motion = State(initialValue: EntrySheetMotion(settled: fixture != nil && fixture?.revealsLive != true, reveals: true))
    }

    private var now: Date { store.ledger.financialNow }
    private var dirty: Bool { form != initial }
    private var canSave: Bool {
        form.draft != nil && (!form.autoPay || form.accountID != nil) && (planID == nil || dirty)
    }
    /// 到日子自动记一笔 is off and cannot be turned on for the payday anchor (see `FixedFlowForm.anchorLocked`).
    private var autoPayLocked: Bool {
        form.anchorLocked(planID: planID, initial: initial, in: store.ledger.current, now: now)
    }
    private var accounts: [Account] {
        store.ledger.current.visibleAccounts.filter { !$0.archived || $0.id == form.accountID }
    }

    var body: some View {
        ZStack {
            RevealSheetContainer(motion: motion, dirty: dirty, askDiscard: askDiscard, onDragStart: { focus = nil }, onClose: close) { atTop, bottom in
                sheet(atTop: atTop, bottom: bottom)
            }
            if pickingAccount {
                AccountListSheet(title: form.inflow ? "收到哪里" : "从哪付", accounts: accounts, selected: form.accountID,
                                 unassigned: "不指定",
                                 pick: { id in form.accountID = id; if id == nil { form.autoPay = false } },
                                 close: { pickingAccount = false })
            }
            if let picker = categoryPicker {
                EntrySheetOverlay(model: picker, onClose: { categoryPicker = nil }).id(picker.id)
            }
            if confirmingDiscard {
                RevealDiscardSheet(title: "不保存改动？", consequence: consequence,
                                   keep: { confirmingDiscard = false },
                                   leave: { confirmingDiscard = false; motion.close(reduced: reduced, onClose: close) })
            }
        }
        .onChange(of: motion.opened) { _, opened in
            if opened { RedrawRenderCounts.hit("planOpened") }
            // A new form: the name takes focus once the reveal has settled, so the keyboard does not rise with it.
            if opened, planID == nil, form.trimmedTitle.isEmpty, RedrawFixture.current?.revealsLive ?? true { focus = .title }
        }
        .onAppear { if RedrawFixture.current == .plan { focus = .title } }
        .onChange(of: form.inflow) { _, inflow in
            form.category = inflow ? FixedFlowEditor.defaultIncomeCategory(in: store) : FixedFlows.defaultExpenseCategory
            if !inflow { form.intoFixedSavings = false }
        }
        .onChange(of: autoPayLocked) { _, locked in if locked { form.autoPay = false } }
        .onChange(of: form.estimated) { _, estimated in if estimated { form.autoPay = false } }
        .onChange(of: form.frequency) { _, frequency in if frequency == .once { form.installments = nil } }
        // Kept alive under the lock (`RevealSheetHosts`): the keyboard must not stay up over it.
        .onChange(of: store.ledger.locked) { _, locked in if locked { focus = nil; categoryPicker = nil } }
    }

    /// The consequence line: only an amount that changed has somewhere to go back to.
    private var consequence: String? {
        guard planID != nil, form.cents != initial.cents, let cents = initial.cents else { return nil }
        return "金额会回到 \(Money.text(cents, currency: false))。"
    }

    // MARK: Sheet

    private func sheet(atTop: Binding<Bool>, bottom: CGFloat) -> some View {
        let _ = RedrawRenderCounts.hit("planSheet")
        return VStack(spacing: .zero) {
            RevealSheetHeader(title: planID == nil ? "加固定收支" : "改固定收支") {
                RevealSheetCloseButton(action: requestClose)
            }
            .frame(height: RedrawSpec.planContentTop, alignment: .top)
            .zIndex(1)
            ZStack(alignment: .bottom) {
                ScrollView {
                    formContent.padding(.bottom, RedrawSpec.planScrollBottom)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .modifier(RevealScrollTop(atTop: atTop))
                LinearGradient(stops: [.init(color: DS.Color.bg.opacity(0), location: 0),
                                       .init(color: DS.Color.bg, location: RedrawSpec.planFadeSolid)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: RedrawSpec.planFadeExtent)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                RevealPrimaryButton(title: planID == nil ? "加上" : "保存", enabled: canSave, identifier: "fixedFlowSave", action: save)
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.bottom, bottom)
            }
        }
        .accessibilityIdentifier("fixedFlowEditor")
    }

    private var formContent: some View {
        VStack(spacing: DS.Space.s12) {
            if planID == nil {
                DSSegmented(choices: [(false, "支出"), (true, "收入")], selection: $form.inflow, width: nil,
                            identifier: { $0 ? "fixedFlowIncome" : "fixedFlowExpense" })
                    // The 44 pt targets reach past the 34 pt track; the board spaces from the track.
                    .padding(.vertical, typeSize.isAccessibilitySize ? .zero : -(DS.Size.tapMin - DS.Size.pillH) / 2)
            }
            card { nameAndAmount }
            card { schedule }
            card { more }
        }
        .padding(.horizontal, DS.Space.s16)
        .animation(DSMotion.animation(.accordion, reduceMotion: reduced), value: moreOpen)
        .animation(DSMotion.animation(.accordion, reduceMotion: reduced), value: expansion)
        .animation(DSMotion.animation(.control, reduceMotion: reduced), value: form.inflow)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: .zero) { content() }
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous))
    }

    // MARK: Name and amount

    @ViewBuilder private var nameAndAmount: some View {
        let filled = !form.trimmedTitle.isEmpty
        HStack(spacing: DS.Space.s12) {
            DSIconView(icon: categoryIcon, size: DS.Size.icon, color: filled ? DS.Color.accentInk : DS.Color.ink3)
                .frame(width: DS.Size.iconTile, height: DS.Size.iconTile)
                .background(filled ? DS.Color.accentSoft : DS.Color.surface, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                .accessibilityHidden(true)
            DSFormTextField(label: "名字", prompt: "名字", text: $form.title, font: DS.Font.tTitle, weight: .regular, identifier: "fixedFlowTitle")
                .focused($focus, equals: .title)
                .submitLabel(.next)
                .onSubmit { focus = .amount }
                // A tap during the reveal would raise the keyboard with the sheet still moving.
                .allowsHitTesting(motion.opened)
        }
        .padding(.horizontal, DS.Space.s16)
        .frame(minHeight: DS.Size.rowBill2)
        .overlay(alignment: .bottom) { separator(DS.Space.s16 + DS.Size.iconTile + DS.Space.s12) }
        row(title: "金额", height: DS.Size.rowBill2) {
            DSFormTextField(label: "金额", prompt: "0.00", text: amountText, font: amountFont, amount: true, identifier: "fixedFlowAmount")
                .focused($focus, equals: .amount)
                .allowsHitTesting(motion.opened)
        }
    }

    /// 9 integer digits shrink from n-spine-lg 20 to t-title 17 rather than wrap.
    private var amountFont: DS.TextStyle {
        let digits = form.amount.split(separator: ".").first?.filter(\.isNumber).count ?? 0
        return digits >= RedrawSpec.planAmountShrinkDigits ? DS.Font.tTitle : DS.Font.nSpineLg
    }

    /// Grouped while it is not being typed in; the plain number while it is.
    private var amountText: Binding<String> {
        Binding(get: {
            if focus == .amount { return form.amount }
            return form.cents.map { Money.text($0, currency: false) } ?? ""
        }, set: { value in
            form.amount = String(value.filter { $0.isNumber || $0 == "." }.prefix(RedrawSpec.planAmountInputLimit))
        })
    }

    private var categoryIcon: DS.Icon {
        store.ledger.current.categories.first { $0.name == form.category && $0.income == form.inflow }?.entryIcon ?? .catOther
    }

    // MARK: Schedule

    @ViewBuilder private var schedule: some View {
        row(title: "多久一次", stacksAtLargeSize: true) {
            HStack(spacing: RedrawSpec.planChipGap) {
                frequencyChip(.monthly, title: Frequency.monthly.label)
                frequencyChip(.yearly, title: Frequency.yearly.label)
                otherChip
            }
        }
        .overlay(alignment: .bottom) { separator(DS.Space.s16) }
        .accessibilityIdentifier("fixedFlowSchedule")
        if expansion == .otherFrequency {
            HStack(spacing: RedrawSpec.planChipGap) {
                ForEach(FixedFlowEditor.otherFrequencies) { value in frequencyChip(value, title: value.label) }
            }
            .padding(.horizontal, DS.Space.s16).padding(.bottom, DS.Space.s12)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .overlay(alignment: .bottom) { separator(.zero) }
            .transition(.opacity)
        }
        Button { toggle(.day) } label: {
            row(title: "哪一天") {
                Text(dayText).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .dsPressStyle()
        .overlay(alignment: .bottom) { separator(DS.Space.s16) }
        .accessibilityValue(dayText)
        .accessibilityIdentifier("fixedFlowDate")
        if expansion == .day {
            Group {
                if form.frequency == .monthly { dayGrid } else {
                    EntryCalendarView(selection: $form.firstDate, today: now, identifier: "fixedFlowCalendar")
                        .padding(.horizontal, DS.Space.s12).padding(.bottom, DS.Space.s12)
                }
            }
            .overlay(alignment: .bottom) { separator(.zero) }
            .transition(.opacity)
        }
        Button { focus = nil; pickingAccount = true } label: {
            row(title: form.inflow ? "收到哪里" : "从哪付") {
                valueWithChevron(icon: account?.kind.icon, text: store.ledger.accountName(form.accountID))
            }
            .contentShape(Rectangle())
        }
        .dsPressStyle()
        .overlay(alignment: .bottom) { separator(DS.Space.s16) }
        .accessibilityIdentifier("fixedFlowAccount")
        Button(action: pickCategory) {
            row(title: "分类") {
                valueWithChevron(icon: categoryIcon, text: Classification.displayCategory(form.category))
            }
            .contentShape(Rectangle())
        }
        .dsPressStyle()
        .accessibilityIdentifier("fixedFlowCategory")
    }

    private var account: Account? { store.ledger.current.accounts.first { $0.id == form.accountID } }

    private var dayText: String {
        switch form.frequency {
        case .monthly: "\(form.monthlyDay) 号"
        case .once: FixedFlowPresentation.monthDay(form.firstDate)
        default: FixedFlowPresentation.monthDay(form.firstDate) + "起"
        }
    }

    private func frequencyChip(_ value: Frequency, title: String) -> some View {
        let on = form.frequency == value
        return Button {
            form.frequency = value
            if expansion == .otherFrequency { expansion = nil }
        } label: { chipLabel(title, on: on, chevron: false) }
            .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("billCycle_" + value.rawValue)
    }

    /// 其他: once a frequency was picked from it, the chip says which.
    private var otherChip: some View {
        let picked = !FixedFlowEditor.otherFrequencies.contains(form.frequency) ? nil : form.frequency
        return Button { toggle(.otherFrequency) } label: {
            chipLabel(picked?.label ?? "其他", on: picked != nil, chevron: true)
        }
        .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
        .accessibilityAddTraits(picked != nil ? .isSelected : [])
        .accessibilityIdentifier("billCycleOther")
    }

    private func chipLabel(_ title: String, on: Bool, chevron: Bool) -> some View {
        HStack(spacing: DS.Space.s4) {
            Text(title).dsText(DS.Font.tPill).fontWeight(on ? .semibold : .regular)
            if chevron { DSIconView(icon: .chevronDown, size: RedrawSpec.planChipChevron, color: on ? DS.Color.accentInk : DS.Color.ink3) }
        }
        .foregroundStyle(on ? DS.Color.accentInk : DS.Color.ink2)
        .padding(.horizontal, DS.Space.s12)
        .frame(minHeight: DS.Size.chipH)
        .background(on ? DS.Color.accentSoft : DS.Color.surface, in: Capsule(style: .continuous))
        .frame(minHeight: DS.Size.tapMin)
        .contentShape(Rectangle())
    }

    private var dayGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.s4), count: RedrawSpec.planDayColumns),
                  spacing: DS.Space.s4) {
            ForEach(1...31, id: \.self) { day in
                let on = form.monthlyDay == day
                Button {
                    form.monthlyDay = day
                    expansion = nil
                } label: {
                    Text("\(day)").dsText(DS.Font.tLabel).fontWeight(on ? .semibold : .regular).monospacedDigit()
                        .foregroundStyle(on ? DS.Color.onAccent : DS.Color.ink)
                        .frame(maxWidth: .infinity, minHeight: DS.Size.tapMin)
                        .background { if on { Capsule(style: .continuous).fill(DS.Color.accent) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                .accessibilityLabel("\(day) 号")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("fixedFlowDay_\(day)")
            }
        }
        .padding(.top, DS.Space.s4).padding(.horizontal, DS.Space.s12).padding(.bottom, DS.Space.s12)
    }

    private func valueWithChevron(icon: DS.Icon?, text: String) -> some View {
        HStack(spacing: RedrawSpec.planValueGap) {
            if let icon { DSIconView(icon: icon, size: RedrawSpec.planRowIcon, color: DS.Color.ink3).accessibilityHidden(true) }
            Text(text).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1)
            DSIconView(icon: .chevron, size: RedrawSpec.planRowChevron, color: DS.Color.chevron).accessibilityHidden(true)
        }
    }

    // MARK: 更多

    @ViewBuilder private var more: some View {
        Button { focus = nil; moreOpen.toggle() } label: {
            HStack {
                Text("更多").dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2)
                Spacer(minLength: DS.Space.s8)
                DSIconView(icon: .chevronDown, size: RedrawSpec.planMoreChevron, color: DS.Color.ink3)
                    .rotationEffect(.degrees(moreOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DS.Space.s16)
            .frame(minHeight: DS.Size.rowBill)
            .contentShape(Rectangle())
        }
        .dsPressStyle()
        .accessibilityAddTraits(moreOpen ? .isSelected : [])
        .accessibilityIdentifier("fixedFlowMore")
        if moreOpen {
            VStack(spacing: .zero) {
                separator(DS.Space.s16).frame(maxWidth: .infinity, alignment: .leading)
                switchRow("金额会变", isOn: $form.estimated, identifier: "fixedFlowEstimated")
                    .overlay(alignment: .bottom) { separator(DS.Space.s16) }
                switchRow("到日子自动记一笔", isOn: $form.autoPay, disabled: autoPayLocked || form.estimated || form.accountID == nil,
                          identifier: "fixedFlowAutoPay")
                    .overlay(alignment: .bottom) { separator(DS.Space.s16) }
                if form.inflow {
                    switchRow("到账放进存着", isOn: $form.intoFixedSavings, identifier: "fixedFlowIntoFixedSavings")
                        .overlay(alignment: .bottom) { separator(DS.Space.s16) }
                }
                if form.frequency != .once { row(title: "期数") { installmentsStepper } }
            }
            .transition(.opacity)
        }
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>, disabled: Bool = false, identifier: String) -> some View {
        HStack(spacing: DS.Space.s12) {
            Text(title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2)
                .opacity(disabled ? RedrawSpec.disabledOpacity : 1)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: .zero)
            DSSwitch(title: title, isOn: isOn, showsTitle: false)
        }
        .padding(.horizontal, DS.Space.s16)
        .frame(minHeight: DS.Size.rowBill)
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }

    private var installmentsStepper: some View {
        HStack(spacing: DS.Space.s4) {
            stepperButton(.minus, enabled: form.installments != nil, label: "少一期") {
                form.installments = form.installments.flatMap { $0 > 1 ? $0 - 1 : nil }
            }
            Text(form.installments.map(String.init) ?? "一直").dsText(DS.Font.tBody).monospacedDigit()
                .foregroundStyle(DS.Color.ink)
                .frame(minWidth: RedrawSpec.planStepperValue)
                .contentTransition(.numericText())
                .accessibilityIdentifier("fixedFlowInstallments")
            stepperButton(.add, enabled: (form.installments ?? 0) < RedrawSpec.planInstallmentsMax, label: "多一期") {
                form.installments = (form.installments ?? 0) + 1
            }
        }
        .animation(DSMotion.animation(.control, reduceMotion: reduced), value: form.installments)
    }

    private func stepperButton(_ icon: DS.Icon, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            DSIconView(icon: icon, size: RedrawSpec.planMoreChevron, color: DS.Color.ink2)
                .frame(width: DS.Size.tapMin, height: DS.Size.chipH)
                .background(DS.Color.surface, in: Capsule(style: .continuous))
                .opacity(enabled ? 1 : RedrawSpec.disabledOpacity)
                .frame(minHeight: DS.Size.tapMin)
                .contentShape(Rectangle())
        }
        .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    // MARK: Rows

    /// Title on the left, value on the right; at accessibility sizes the value goes under the title.
    private func row<Value: View>(title: String, height: CGFloat = DS.Size.rowBill, stacksAtLargeSize: Bool = true,
                                  @ViewBuilder value: () -> Value) -> some View {
        let layout = typeSize.isAccessibilitySize && stacksAtLargeSize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.s4))
            : AnyLayout(HStackLayout(spacing: DS.Space.s12))
        return layout {
            Text(title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2).fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: .zero) }
            value()
        }
        .padding(.horizontal, DS.Space.s16)
        .padding(.vertical, typeSize.isAccessibilitySize ? DS.Space.s8 : .zero)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
    }

    private func separator(_ leading: CGFloat) -> some View {
        DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, leading).accessibilityHidden(true)
    }

    // MARK: Actions

    private func toggle(_ part: FixedFlowExpansion) {
        focus = nil
        expansion = expansion == part ? nil : part
    }

    private func pickCategory() {
        focus = nil
        // Only the category panel opens; nothing is written for this stand-in.
        let entry = Entry(date: now, amount: form.cents ?? 0, nature: form.inflow ? .income : .expense,
                          accountID: form.accountID ?? UUID(), title: form.trimmedTitle, category: form.category)
        categoryPicker = store.categoryPicker(for: entry) { assignment in form.category = assignment.category }
    }

    private func requestClose() {
        focus = nil
        if dirty { askDiscard() } else { motion.close(reduced: reduced, onClose: close) }
    }

    private func askDiscard() {
        focus = nil
        confirmingDiscard = true
    }

    private func save() {
        guard canSave else { return }
        var saving = form
        if autoPayLocked { saving.autoPay = false }
        let now = now, planID = planID, initial = initial
        if store.update(planID == nil ? "加上固定收支" : "改固定收支", entryMotion: false, { ledger in
            try saving.saving(planID: planID, initial: initial, in: ledger, now: now)?.change?.apply(to: &ledger)
        }) {
            focus = nil
            store.navigation.fixedFlowEditor?.saved = true
            motion.close(reduced: reduced, sealed: true, onClose: close)
        }
    }

    // MARK: Loading

    static let otherFrequencies: [Frequency] = [.once, .weekly, .fortnightly, .quarterly, .halfYearly]

    static func defaultIncomeCategory(in store: AppStore) -> String {
        let names = FixedFlows.categories(inflow: true, in: store.ledger.current)
        return names.first { $0 == "其他收入" } ?? names.last ?? "其他收入"
    }
}
