import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Which fixed flow the editor is open for: a new one, or `planID`.
/// 加固定收支 / 改固定收支 as it opens: the plan's form, the same form with a design fixture applied, and whether
/// 到日子自动记一笔 is locked off.
struct FixedFlowOpening {
    let initial: FixedFlowForm
    let form: FixedFlowForm
    let autoPayLocked: Bool

    @MainActor init(planID: UUID?, store: AppStore) {
        let ledger = store.ledger.current, now = store.ledger.financialNow
        var start = FixedFlowForm.load(planID: planID, in: ledger, now: now)
        if start.anchorLocked(planID: planID, initial: start, in: ledger, now: now) { start.autoPay = false }
        var form = start
        RedrawFixture.current?.adjustPlanForm(&form)
        initial = start; self.form = form
        autoPayLocked = form.anchorLocked(planID: planID, initial: start, in: ledger, now: now)
    }

    /// Held by the host for its lifetime: the opening of the request on screen, loaded on its first pass only, so
    /// later passes neither repeat the work nor make the host depend on the ledger.
    @MainActor final class Cache {
        private var entry: (id: UUID, opening: FixedFlowOpening)?
        func opening(for request: FixedFlowEditorRequest, store: AppStore) -> FixedFlowOpening {
            if let entry, entry.id == request.id { return entry.opening }
            let opening = FixedFlowOpening(planID: request.planID, store: store)
            entry = (request.id, opening)
            return opening
        }
    }
}

struct FixedFlowEditorRequest: Equatable, Identifiable {
    let id = UUID()
    var planID: UUID?
    /// Written already: only the close spring is left, so a lock drops the request instead of keeping it.
    var saved = false
    /// The editor holds changes a replacement would lose (`AppStore.requestCaptureSheet` asks first).
    var dirty = false
    /// 不保存 was accepted: only the close spring is left, so like `saved` it holds nothing a shortcut would lose.
    var leaving = false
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
    /// A brand picked on 图标; nil (自动) follows the name, so renaming never changes a picked one.
    var iconSlug: String?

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
                              estimated: estimated, intoFixedSavings: inflow && intoFixedSavings, iconSlug: iconSlug)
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
            form.iconSlug = edit.iconSlug
        } else {
            form.monthlyDay = Dates.calendar.component(.day, from: now)
            form.firstDate = Dates.day(now)
            form.accountID = ManualBookkeeping.defaultAccount(in: ledger)?.id
        }
        return form
    }

    /// What saving writes, and the plan it writes; `change` is nil when an edit changes nothing.
    /// Only fields changed since `initial` are applied, onto the plan as it is now (`FixedFlows.update(edited:opening:)`):
    /// a rename keeps the schedule even when sync settled or skipped an installment while the sheet was open.
    func saving(planID: UUID?, initial: FixedFlowForm, in ledger: Ledger, now: Date) throws -> (change: ChangeSet?, plan: Plan)? {
        guard let draft else { return nil }
        guard let planID else {
            let plan = FixedFlows.newPlan(draft, now: now)
            return (ChangeSet(source: "用户操作", reason: "加上固定收支", items: [.addPlan(plan)]), plan)
        }
        // Sync removed it while the sheet was open: saving says so and the draft stays.
        guard let old = ledger.plans.first(where: { $0.id == planID }),
              let current = FixedFlows.edit(planID: planID, in: ledger, now: now) else { throw YubaiError.invalid("找不到要修改的安排。") }
        do {
            let change = try FixedFlows.update(planID: planID, edited: edit(on: current), opening: initial.edit(on: current),
                                               in: ledger, now: now)
            let plan = change.items.lazy.compactMap { item -> Plan? in
                if case let .updatePlan(plan) = item { return plan }
                return nil
            }.first ?? old
            return (change, plan)
        } catch FixedFlowEditError.noChanges {
            return (nil, old)
        }
    }

    /// This form as `FixedFlows.update(edited:opening:)` compares it (`monthlyDay` is the grid's day).
    private func edit(on base: FixedFlowEdit) -> FixedFlowEdit {
        var edit = base
        edit.title = trimmedTitle; edit.amount = cents ?? 0; edit.frequency = frequency; edit.date = Dates.day(firstDate)
        edit.monthlyDay = monthlyDay; edit.accountID = accountID; edit.category = category; edit.installments = installments
        edit.autoPay = autoPay; edit.estimated = estimated; edit.intoFixedSavings = inflow && intoFixedSavings
        edit.iconSlug = iconSlug
        return edit
    }

    /// The payday anchor `FixedFlows.autoSettle` never records (`FixedFlows.confirmedPaydayAnchorID`, any frequency),
    /// judged on the ledger this form would save, not the one it opened on.
    func anchorLocked(planID: UUID?, initial: FixedFlowForm, in ledger: Ledger, now: Date) -> Bool {
        // Only income can anchor, and only with arrival confirmation on: the rest never pays the preview's cost.
        guard inflow, ledger.paydayConfirmSince != nil else { return false }
        var probe = self; probe.autoPay = false
        guard let saved = try? probe.saving(planID: planID, initial: initial, in: ledger, now: now) else { return false }
        var preview = ledger
        if let index = preview.plans.firstIndex(where: { $0.id == saved.plan.id }) { preview.plans[index] = saved.plan }
        else { preview.plans.append(saved.plan) }
        return FixedFlows.confirmedPaydayAnchorID(in: preview, now: now) == saved.plan.id
    }

    /// What the anchor lock depends on, short of the name (judged once typing in it ends): the amount only by
    /// whether it reads (`saving` needs one), never by its digits.
    var anchorInputs: [AnyHashable] { [inflow, frequency, monthlyDay, firstDate, accountID, category, autoPay, cents != nil, installments] }

    /// YHU-11 3A: when editing moves a plan's schedule earlier than today in this month, returns that backdated date.
    func backdatedPendingDate(planID: UUID?, initial: FixedFlowForm, in ledger: Ledger, now: Date) -> Date? {
        guard let planID, let current = FixedFlows.edit(planID: planID, in: ledger, now: now) else { return nil }
        return FixedFlows.backdatedPendingDate(planID: planID, edited: edit(on: current), opening: initial.edit(on: current), in: ledger, now: now)
    }
}

/// The part of the form opened in place under its row.
enum FixedFlowExpansion: Equatable {
    case otherFrequency, day
}

private enum FixedFlowField: Hashable {
    case title
}

/// 加固定收支 / 改固定收支 (canvas C1-Plan…): the self-drawn reveal sheet, 支出 / 收入 on top for a new one.
struct FixedFlowEditor: View {
    let store: AppStore
    /// This editor's `navigation.fixedFlowEditor` request.
    let requestID: UUID
    let planID: UUID?
    let close: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var motion: EntrySheetMotion
    @State private var form: FixedFlowForm
    /// The form as it opened: taken once per request, not again when a ledger change rebuilds this view.
    @State private var initial: FixedFlowForm
    @State private var moreOpen: Bool
    @State private var expansion: FixedFlowExpansion?
    @State private var pickingAccount = false
    @State private var pickingIcon: Bool
    @State private var categoryPicker: EntrySheetViewModel?
    @State private var confirmingDiscard = false
    /// The shortcut the confirm is answering (nil: the person's own close). Its buttons act on this one only.
    @State private var askingFor: UUID?
    /// 到日子自动记一笔 is off and cannot be turned on for the payday anchor (see `FixedFlowForm.anchorLocked`).
    /// Worked out when what it depends on changes, not on every keystroke or reveal frame; again at save.
    @State private var autoPayLocked: Bool
    /// Set once the save went through: a second tap during the close spring writes nothing.
    @State private var saved = false
    /// 停掉's confirm is up (YHU-13).
    @State private var stopping = false
    @FocusState private var focus: FixedFlowField?
    /// 金额 on the slot's 3×4 keypad (YHU-18 K13); nil while the keypad is down.
    @State private var typing: SlotAmount?

    /// The form as it opens, worked out once per request by the host (`FixedFlowOpening.Cache`), not on every rebuild.
    init(store: AppStore, requestID: UUID, planID: UUID?, opening: FixedFlowOpening, close: @escaping () -> Void) {
        self.store = store
        self.requestID = requestID
        self.planID = planID
        self.close = close
        let fixture = RedrawFixture.current
        _initial = State(initialValue: opening.initial)
        _form = State(initialValue: opening.form)
        _autoPayLocked = State(initialValue: opening.autoPayLocked)
        _moreOpen = State(initialValue: fixture?.planMoreOpen ?? (planID != nil && opening.initial.moreIsSet))
        _expansion = State(initialValue: fixture?.planExpansion)
        _confirmingDiscard = State(initialValue: fixture == .planDiscard)
        _pickingIcon = State(initialValue: fixture == .planIcon)
        _motion = State(initialValue: EntrySheetMotion(settled: fixture != nil && fixture?.revealsLive != true))
    }

    private var now: Date { store.ledger.financialNow }
    private var dirty: Bool { form != initial }
    private var canSave: Bool {
        form.draft != nil && (!form.autoPay || form.accountID != nil) && (planID == nil || dirty)
    }
    private func refreshAnchorLock() {
        RedrawRenderCounts.hit("planAnchorCheck")
        autoPayLocked = form.anchorLocked(planID: planID, initial: initial, in: store.ledger.current, now: now)
    }
    private var accounts: [Account] {
        store.ledger.current.visibleAccounts.filter { !$0.archived || $0.id == form.accountID }
    }

    var body: some View {
        ZStack {
            RevealSheetContainer(motion: motion, dirty: dirty, askDiscard: askDiscard, onDragStart: { dismissInput() }, onClose: close) { atTop, bottom in
                sheet(atTop: atTop, bottom: bottom)
            }
            if pickingAccount {
                AccountListSheet(title: form.inflow ? "收到哪里" : "从哪付", accounts: accounts, selected: form.accountID,
                                 unassigned: "不指定",
                                 pick: { id in form.accountID = id; if id == nil { form.autoPay = false } },
                                 close: { pickingAccount = false })
            }
            if pickingIcon {
                PlanIconSheet(categoryIcon: categoryIcon, selected: form.iconSlug,
                              done: { form.iconSlug = $0 }, close: { pickingIcon = false })
            }
            if let picker = categoryPicker {
                EntrySheetOverlay(model: picker, onClose: { categoryPicker = nil }).id(picker.id)
            }
            if stopping, let plan = runningPlan {
                stopSheet(plan)
            }
            if confirmingDiscard {
                RevealDiscardSheet(title: "不保存改动？", consequence: consequence,
                                   keep: { confirmingDiscard = false; store.navigation.dropCapture(askingFor); askingFor = nil },
                                   leave: {
                                       // Leaving from now on: a shortcut arriving during the close spring opens at
                                       // once. A newer one than this confirm answers keeps the draft and is asked about.
                                       guard store.navigation.leaveDraft(requestID, answering: askingFor) else {
                                           askingFor = store.navigation.captureAwaitingDiscard?.id; return
                                       }
                                       confirmingDiscard = false; askingFor = nil
                                       motion.close(reduced: reduced) {
                                           // Nil if a newer shortcut took over meanwhile.
                                           let next = store.navigation.takeAfterLeave(requestID)
                                           close()
                                           if let next { store.requestCaptureSheet(next) }
                                       }
                                   })
            }
        }
        .onChange(of: motion.opened) { _, opened in
            if opened { RedrawRenderCounts.hit("planOpened") }
            // A new form: the name takes focus once the reveal has settled, so the keyboard does not rise with it.
            // Not under the lock: a reveal that settles there must not raise the keyboard over it.
            if opened, !store.ledger.locked, planID == nil, form.trimmedTitle.isEmpty, RedrawFixture.current?.revealsLive ?? true { focus = .title }
        }
        .onChange(of: form.anchorInputs) { _, _ in refreshAnchorLock() }
        .onChange(of: dirty, initial: true) { _, dirty in
            store.navigation.updateDraft(requestID, dirty: dirty)
        }
        // A shortcut waits to open something else and this draft is the one to ask (`AppStore.requestCaptureSheet`).
        .onChange(of: store.navigation.captureAwaitingDiscard?.id) { _, _ in
            guard let pending = store.navigation.captureAwaitingDiscard, pending.owner == requestID else { return }
            // The 图标 search keeps its own focus: the sheet goes, so the confirm is not under the keyboard.
            dismissInput(); pickingIcon = false; askingFor = pending.id; confirmingDiscard = true
        }
        .onChange(of: store.ledger.ledgerRevision) { _, _ in refreshAnchorLock() }
        .onChange(of: store.ledger.timeRevision) { _, _ in refreshAnchorLock() }
        .onChange(of: focus) { old, new in
            if old == .title { refreshAnchorLock() }
            if new != nil, typing != nil { withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { typing = nil } }
        }
        .onAppear { if RedrawFixture.current == .plan { focus = .title } }
        .onChange(of: form.inflow) { _, inflow in
            form.category = inflow ? FixedFlowEditor.defaultIncomeCategory(in: store) : FixedFlows.defaultExpenseCategory
            if !inflow { form.intoFixedSavings = false }
        }
        .onChange(of: autoPayLocked) { _, locked in if locked { form.autoPay = false } }
        .onChange(of: form.estimated) { _, estimated in if estimated { form.autoPay = false } }
        .onChange(of: form.frequency) { _, frequency in if frequency == .once { form.installments = nil } }
        // Kept alive under the lock (`RevealSheetHosts`): the keyboard must not stay up over it, and panels on top fold
        // away as 拍小票's do (a shortcut the confirm held asks again after unlocking: `NavigationState.reissueCaptureAfterUnlock`).
        .onChange(of: store.ledger.locked) { _, locked in
            if locked { dismissInput(); categoryPicker = nil; pickingIcon = false; confirmingDiscard = false; stopping = false; askingFor = nil }
        }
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
                    .padding(.bottom, typing == nil ? bottom : DS.Space.s8)
            }
            // The keypad rises into the system keyboard's slot: a name and an amount swap in one place.
            if typing != nil {
                DSKeypad(onKey: pressAmount, variant: .digits)
                    .frame(minHeight: KeyboardSlot.heightAboveHomeIndicator, alignment: .top)
                    .padding(.bottom, bottom)
                    .background(DS.Color.tray)
                    .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .accessibilityElement(children: .contain).accessibilityIdentifier("keypadSlot")
            }
        }
        .modifier(KeyboardSlotMeasure())
        .accessibilityIdentifier("fixedFlowEditor")
    }

    private var formContent: some View {
        VStack(spacing: DS.Space.s12) {
            if planID == nil {
                DSSegmented(choices: [(false, "支出"), (true, "收入")],
                            selection: Binding(get: { form.inflow }, set: { next in
                                withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { form.inflow = next }
                            }),
                            width: nil,
                            identifier: { $0 ? "fixedFlowIncome" : "fixedFlowExpense" })
                    // The 44 pt targets reach past the 34 pt track; the board spaces from the track.
                    .padding(.vertical, typeSize.isAccessibilitySize ? .zero : -(DS.Size.tapMin - DS.Size.pillH) / 2)
            }
            card { nameAndAmount }
            card { schedule }
            if let pendingDate = backdatedPendingDate {
                Text("\(Dates.calendar.component(.month, from: pendingDate)) 月 \(Dates.calendar.component(.day, from: pendingDate)) 号将列入待确认")
                    .dsText(DS.Font.tCaption)
                    .monospacedDigit()
                    .foregroundStyle(DS.Color.warnInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, DS.Space.s4)
                    .accessibilityIdentifier("fixedFlowBackdateNotice")
            }
            card { more }
            if runningPlan != nil { stopButton }
        }
        .padding(.horizontal, DS.Space.s16)
    }

    // MARK: 停掉 (YHU-13)

    /// The plan this editor changes, while it still runs: only that one can be stopped.
    private var runningPlan: Plan? {
        guard let planID else { return nil }
        // 一次 is left out: the 已停掉 list holds repeating plans only, so a stopped one-off could not be found again.
        return store.ledger.current.plans.first {
            $0.id == planID && $0.frequency != .once && $0.active && $0.endDate == nil && $0.stoppedAt == nil
        }
    }

    private var stopButton: some View {
        // Off while there are unsaved changes: stopping closes the editor and would drop them unasked.
        Button { dismissInput(); stopping = true } label: {
            Text("停掉").dsText(DS.Font.tLabelStrong).foregroundStyle(dirty ? DS.Color.chevron : DS.Color.warnStrong)
                .frame(maxWidth: .infinity, minHeight: DS.Size.tapMin)
                .contentShape(Rectangle())
        }
        .dsPressStyle()
        .disabled(dirty)
        .accessibilityHint("以后不再生成这项固定收支，已记的账单保留")
        .accessibilityIdentifier("fixedFlowStop")
    }

    /// No period left unrecorded: one 停掉. A period that came due and was not recorded is settled or skipped first.
    private func stopSheet(_ plan: Plan) -> some View {
        let pending = FixedFlows.unsettled(planID: plan.id, in: store.ledger.current, now: now)
        let choices: [RevealChoiceSheet.Choice]
        var consequence: String?
        if pending.isEmpty {
            choices = [.init(title: "停掉", warn: true, identifier: "fixedFlowStopConfirm") { stop(nil) }]
        } else {
            let one = pending.count == 1
            consequence = one ? Dates.monthDay(pending[0].date, relativeTo: now) + (plan.inflow ? "那期还没收到" : "那期还没记")
                : "还有 \(pending.count.formatted()) 期没记"
            choices = [
                .init(title: one ? "这期记一笔再停" : "记下 \(pending.count.formatted()) 期再停", identifier: "fixedFlowStopSettle") { stop(.settle) },
                .init(title: one ? "这期没发生，直接停" : "都没发生，直接停", warn: true, identifier: "fixedFlowStopSkip") { stop(.skip) },
            ]
        }
        return RevealChoiceSheet(title: "停掉「\(plan.title)」？", consequence: consequence, choices: choices,
                                 identifier: "fixedFlowStopSheet", cancel: { stopping = false })
    }

    private func stop(_ resolution: FixedFlowStopResolution?) {
        guard let plan = runningPlan, !saved else { stopping = false; return }
        let now = now
        stopping = false
        if store.update("停掉固定收支", entryMotion: false, toast: "已停掉「\(plan.title)」", { ledger in
            try FixedFlows.stop(planID: plan.id, resolution: resolution, in: ledger, now: now).apply(to: &ledger)
        }) {
            saved = true
            dismissInput()
            store.navigation.updateDraft(requestID, saved: true)
            motion.close(reduced: reduced, sealed: true, onClose: close)
        }
    }

    private var backdatedPendingDate: Date? {
        form.backdatedPendingDate(planID: planID, initial: initial, in: store.ledger.current, now: now)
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
            Button { dismissInput(); pickingIcon = true } label: { nameTile(filled: filled) }
                .dsPressStyle()
                .padding(-RedrawSpec.planNameTileReach)
                .accessibilityLabel("图标，" + iconName)
                .accessibilityIdentifier("fixedFlowIcon")
                .allowsHitTesting(motion.opened)
            DSFormTextField(label: "名字", prompt: "名字", text: $form.title, font: DS.Font.tTitle, weight: .regular, identifier: "fixedFlowTitle")
                .focused($focus, equals: .title)
                .submitLabel(.next)
                .onSubmit { openAmount() }
                // A tap during the reveal would raise the keyboard with the sheet still moving.
                .allowsHitTesting(motion.opened)
        }
        .padding(.horizontal, DS.Space.s16)
        .frame(minHeight: DS.Size.rowBill2)
        .overlay(alignment: .bottom) { separator(DS.Space.s16 + DS.Size.iconTile + DS.Space.s12) }
        row(title: "金额", height: DS.Size.rowBill2) {
            Button(action: openAmount) {
                Text(amountShown.isEmpty ? "0.00" : amountShown)
                    .dsText(amountFont).monospacedDigit()
                    .foregroundStyle(amountShown.isEmpty ? DS.Color.ink3 : DS.Color.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: DS.Size.tapMin, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottom) {
                if typing != nil { Rectangle().fill(DS.Color.accent).frame(height: DS.Stroke.focus).transition(.opacity) }
            }
            .accessibilityLabel("金额")
            .accessibilityValue(amountShown.isEmpty ? "未填" : amountShown)
            .accessibilityIdentifier("fixedFlowAmount")
            .allowsHitTesting(motion.opened)
        }
    }

    /// What the name tile shows: the picked brand, else the brand the name reads as (`BrandIcons.match`, the rule
    /// list rows and calendar marks use), else the category's icon. Following the name, it crossfades (snappy).
    private var tileBrand: String? {
        form.iconSlug ?? (form.trimmedTitle.isEmpty ? nil : DSBrandCatalog.resolve(name: form.trimmedTitle, slug: nil)?.slug)
    }

    /// What VoiceOver reads after 图标: the brand's name, else the category.
    private var iconName: String {
        tileBrand.flatMap { BrandIcons.icon($0)?.shortName } ?? Classification.displayCategory(form.category)
    }

    private func nameTile(filled: Bool) -> some View {
        let brand = tileBrand
        return ZStack {
            Group {
                if let brand { DSBrandTile(name: brand, slug: brand, size: DS.Size.iconTile) }
                else {
                    DSIconView(icon: categoryIcon, size: DS.Size.icon, color: filled ? DS.Color.accentInk : DS.Color.ink3)
                        .frame(width: DS.Size.iconTile, height: DS.Size.iconTile)
                        .background(filled ? DS.Color.accentSoft : DS.Color.surface, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                }
            }
            .id(brand ?? "")
            .transition(.opacity)
        }
        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
        .contentShape(Rectangle())
        .animation(DSMotion.animation(.control, reduceMotion: reduced), value: brand)
    }

    /// 9 integer digits shrink from n-spine-lg 20 to t-title 17 rather than wrap.
    private var amountFont: DS.TextStyle {
        let digits = form.amount.split(separator: ".").first?.filter(\.isNumber).count ?? 0
        return digits >= RedrawSpec.planAmountShrinkDigits ? DS.Font.tTitle : DS.Font.nSpineLg
    }

    /// Grouped while it is not being typed in; the digits as typed while it is.
    private var amountShown: String {
        if let typing { return typing.text }
        return form.cents.map { Money.text($0, currency: false) } ?? ""
    }

    private func openAmount() {
        focus = nil
        withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { typing = SlotAmount(form.cents) }
    }

    private func pressAmount(_ key: String) {
        guard var next = typing else { return }
        next.press(key)
        typing = next
        form.amount = next.amount.map { $0 > 0 ? Money.input($0) : "" } ?? ""
    }

    /// Puts down whichever input is up: the system keyboard or the slot's keypad.
    private func dismissInput() {
        focus = nil
        if typing != nil { withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { typing = nil } }
    }

    private var categoryIcon: DS.Icon {
        DSBrandCatalog.categoryIcon(form.category, inflow: form.inflow, in: store.ledger.current)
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
                ForEach(otherFrequencies) { value in frequencyChip(value, title: value.label) }
            }
            .padding(.horizontal, DS.Space.s16).padding(.bottom, DS.Space.s12)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .overlay(alignment: .bottom) { separator(.zero) }
            .clipped()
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
            .clipped()
            .transition(.opacity)
        }
        Button { dismissInput(); pickingAccount = true } label: {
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
            withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) {
                form.frequency = value
                if expansion == .otherFrequency { expansion = nil }
            }
        } label: { chipLabel(title, on: on, chevron: false) }
            .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("billCycle_" + value.rawValue)
    }

    /// 其他: once a frequency was picked from it, the chip says which.
    private var otherChip: some View {
        let picked = !otherFrequencies.contains(form.frequency) ? nil : form.frequency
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
        let columns = RedrawSpec.planDayColumns
        let rows = stride(from: 1, through: 31, by: columns).map { start in
            Array(start..<min(start + columns, 32))
        }
        return Grid(horizontalSpacing: DS.Space.s4, verticalSpacing: DS.Space.s4) {
            ForEach(rows, id: \.first) { days in
                GridRow {
                    ForEach(days, id: \.self) { day in
                        let on = form.monthlyDay == day
                        Button {
                            form.monthlyDay = day
                            withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) {
                                expansion = nil
                            }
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
                    if days.count < columns {
                        ForEach(0..<(columns - days.count), id: \.self) { _ in
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .gridCellUnsizedAxes(.vertical)
                                .accessibilityHidden(true)
                        }
                    }
                }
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
        Button {
            dismissInput()
            withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) { moreOpen.toggle() }
        } label: {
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
            .clipped()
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
        .fixedSize(horizontal: false, vertical: true)
    }

    private func separator(_ leading: CGFloat) -> some View {
        DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, leading).accessibilityHidden(true)
    }

    // MARK: Actions

    private func toggle(_ part: FixedFlowExpansion) {
        dismissInput()
        withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) {
            expansion = expansion == part ? nil : part
        }
    }

    private func pickCategory() {
        dismissInput()
        // Only the category panel opens; nothing is written for this stand-in.
        let entry = Entry(date: now, amount: form.cents ?? 0, nature: form.inflow ? .income : .expense,
                          accountID: form.accountID ?? UUID(), title: form.trimmedTitle, category: form.category)
        categoryPicker = store.categoryPicker(for: entry) { assignment in form.category = assignment.category }
    }

    private func requestClose() {
        dismissInput()
        if dirty { askDiscard() } else { motion.close(reduced: reduced, onClose: close) }
    }

    private func askDiscard() {
        dismissInput()
        confirmingDiscard = true
    }

    private func save() {
        guard canSave, !saved else { return }
        var saving = form
        // Judged again here: the name may have changed since the lock was last worked out.
        if saving.anchorLocked(planID: planID, initial: initial, in: store.ledger.current, now: now) { saving.autoPay = false }
        let now = now, planID = planID, initial = initial
        if store.update(planID == nil ? "加上固定收支" : "改固定收支", entryMotion: false, { ledger in
            try saving.saving(planID: planID, initial: initial, in: ledger, now: now)?.change?.apply(to: &ledger)
        }) {
            saved = true
            dismissInput()
            store.navigation.updateDraft(requestID, saved: true)
            motion.close(reduced: reduced, sealed: true, onClose: close)
        }
    }

    // MARK: Loading

    /// 其他's choices. A new plan has no 一次: the 固定收支 page lists only repeating ones, so it would vanish once added.
    private var otherFrequencies: [Frequency] {
        [.once, .weekly, .fortnightly, .quarterly, .halfYearly].filter { $0 != .once || planID != nil }
    }

    static func defaultIncomeCategory(in store: AppStore) -> String {
        let names = FixedFlows.categories(inflow: true, in: store.ledger.current)
        return names.first { $0 == "其他收入" } ?? names.last ?? "其他收入"
    }
}
