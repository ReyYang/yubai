import SwiftUI
import YubaiCore
import YubaiDesignSystem

struct FixedFlowEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var planID: UUID? = nil
    @State private var title = ""
    @State private var amount = ""
    @State private var frequency = Frequency.monthly
    @State private var date = Dates.now
    @State private var accountID: UUID?
    @State private var category = "其他支出"
    @State private var inflow = false
    @State private var autoPay = false
    @State private var estimated = false
    @State private var intoFixedSavings = false
    @State private var installments: Int?
    @State private var pickingDate = false
    @State private var initialized = false
    @State private var initialSignature = ""
    @State private var confirmingDiscard = false
    private var accounts: [Account] { store.ledger.current.visibleAccounts.filter { !$0.archived || $0.id == accountID } }
    private var saved: Plan? { store.ledger.plans.first { $0.id == planID } }
    private var cents: Int64? { try? Money.parse(amount) }
    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (cents ?? 0) > 0 &&
            (!autoPay || accountID != nil) && (planID == nil || signature != initialSignature)
    }
    private var signature: String {
        [title, amount, frequency.rawValue, Dates.text(date), accountID?.uuidString ?? "", category,
         String(inflow), String(autoPay), String(estimated), String(intoFixedSavings), installments.map(String.init) ?? ""].joined(separator: "|")
    }
    var body: some View {
        EntryForm(title: planID == nil ? "加一个账单" : "改账单", actionTitle: planID == nil ? "加上" : "保存", enabled: canSave,
                  scrollIdentifier: "fixedFlowEditor", cancel: cancel, save: save) {
            amountCard
            scheduleCard
            moreCard
        }.amountPrivacy(store.ledger.preferences.hideAmounts)
            .entryDiscardGuard(dirty: initialized && signature != initialSignature, amount: cents ?? 0, confirming: $confirmingDiscard)
            .onAppear(perform: load)
            .onChange(of: inflow) { _, value in
                if planID == nil { category = value ? "其他收入" : "其他支出" }
                if !value { intoFixedSavings = false }
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            .presentationDetents([.large])
            #endif
    }
    private var amountCard: some View {
        Card(style: .list) {
            VStack(spacing: YubaiSpace.none) {
                CardTextFieldRow(title: "名字", text: $title, identifier: "fixedFlowTitle",
                                 leading: AnyView(BillBrandIcon(title: title, category: category, inflow: inflow)), autofocus: true)
                EntryFormDivider()
                MoneyInputRow(title: "金额", text: $amount, identifier: "fixedFlowAmount")
            }
        }
    }
    private var scheduleCard: some View {
        Card(style: .list) {
            VStack(spacing: YubaiSpace.none) {
                EntryFormRow(title: "多久一次") { cycles }.accessibilityIdentifier("fixedFlowSchedule")
                EntryFormDivider()
                EntryFormRow(title: "哪一天") {
                    Button { pickingDate.toggle() } label: {
                        Text(frequency == .monthly ? "\(Dates.calendar.component(.day, from: date)) 号" : FixedFlowPresentation.monthDay(date))
                            .yubaiFont(YubaiFont.row).fixedSize().frame(minHeight: YubaiSize.tapMin)
                    }.buttonStyle(PressButtonStyle()).accessibilityLabel(frequency == .yearly ? "几月几号" : "哪一天")
                        .accessibilityIdentifier("fixedFlowDate")
                }
                if pickingDate { EntryCalendarView(selection: $date, today: store.ledger.financialNow, identifier: "fixedFlowCalendar") }
                EntryFormDivider()
                EntryFormRow(title: inflow ? "收到哪里" : "从哪付") {
                    Menu {
                        Button("未指定") { accountID = nil; autoPay = false }
                        ForEach(accounts) { account in Button(account.name) { accountID = account.id } }
                    } label: { Text(store.ledger.accountName(accountID)).yubaiFont(YubaiFont.row).lineLimit(1) }
                        .accessibilityIdentifier("fixedFlowAccount")
                }
            }
        }
    }
    private var cycles: some View {
        ChipFlow {
            cycleChip(.monthly)
            cycleChip(.yearly)
            Menu {
                ForEach(Frequency.allCases.filter { $0 != .monthly && $0 != .yearly }) { value in Button(value.label) { frequency = value } }
            } label: {
                Text(frequency == .monthly || frequency == .yearly ? "其他" : frequency.label).fixedSize().padding(.horizontal, YubaiSpace.space12).frame(minHeight: YubaiSize.tapMin)
                    .background(YubaiColor.card, in: Capsule())
            }.accessibilityIdentifier("billCycleOther")
        }
    }
    private func cycleChip(_ value: Frequency) -> some View {
        Button { frequency = value } label: {
            Text(value.label).yubaiFont(YubaiFont.callout).fixedSize().padding(.horizontal, YubaiSpace.space12).frame(minHeight: YubaiSize.tapMin)
                .foregroundStyle(frequency == value ? YubaiColor.canvas : YubaiColor.label)
                .background(frequency == value ? YubaiColor.label : YubaiColor.card, in: Capsule())
        }.buttonStyle(PressButtonStyle()).accessibilityIdentifier("billCycle_" + value.rawValue)
            .accessibilityAddTraits(frequency == value ? .isSelected : [])
    }
    private var moreCard: some View {
        Card(style: .list) {
            DisclosureGroup("更多") {
                VStack(spacing: YubaiSpace.none) {
                    if planID == nil { Toggle("要收", isOn: $inflow).frame(minHeight: YubaiSize.buttonHeight) }
                    EntryFormRow(title: "分类") {
                        Picker("分类", selection: $category) {
                            ForEach(FixedFlows.categories(inflow: inflow, in: store.ledger.current), id: \.self) { Text(Classification.displayCategory($0)).tag($0) }
                        }.labelsHidden().accessibilityIdentifier("fixedFlowCategory")
                    }
                    Toggle("金额会变", isOn: Binding(get: { estimated }, set: { value in estimated = value; if value { autoPay = false } })).frame(minHeight: YubaiSize.buttonHeight).accessibilityIdentifier("fixedFlowEstimated")
                    Toggle("到日子自动记一笔", isOn: $autoPay).frame(minHeight: YubaiSize.buttonHeight).disabled(accountID == nil || estimated).accessibilityIdentifier("fixedFlowAutoPay")
                    if inflow { Toggle("到账放进存着", isOn: $intoFixedSavings).frame(minHeight: YubaiSize.buttonHeight).accessibilityIdentifier("fixedFlowIntoFixedSavings") }
                    Stepper(value: Binding(get: { installments ?? 0 }, set: { installments = $0 == 0 ? nil : $0 }), in: 0...2400) {
                        Text(installments.map { "共 \($0) 期" } ?? "一直")
                    }.frame(minHeight: YubaiSize.buttonHeight).accessibilityIdentifier("fixedFlowInstallments")
                }
            }.yubaiFont(YubaiFont.row).tint(YubaiColor.toggleOn).padding(.vertical, YubaiSpace.space8)
        }
    }
    private func load() {
        guard !initialized else { return }
        if let saved, let edit = FixedFlows.edit(planID: saved.id, in: store.ledger.current, now: store.ledger.financialNow) {
            title = edit.title; amount = Money.editableText(edit.amount)
            frequency = edit.frequency; date = edit.date; accountID = edit.accountID; category = edit.category
            inflow = edit.inflow; autoPay = edit.autoPay; estimated = edit.estimated
            intoFixedSavings = edit.intoFixedSavings; installments = edit.installments
        } else { date = store.ledger.financialNow; accountID = ManualBookkeeping.defaultAccount(in: store.ledger.current)?.id }
        initialSignature = signature; initialized = true
    }
    private func cancel() { if signature != initialSignature { confirmingDiscard = true } else { dismiss() } }
    private func save() {
        guard canSave, let amount = cents else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines), now = store.ledger.financialNow
        if store.update(planID == nil ? "加上账单" : "改账单", entryMotion: false, { ledger in
            if let planID {
                do {
                    let change = try FixedFlows.update(planID: planID, title: name, amount: amount, frequency: frequency, date: date,
                                                  accountID: accountID, category: category, installments: installments, autoPay: autoPay, estimated: estimated,
                                                  in: ledger, now: now, intoFixedSavings: intoFixedSavings)
                    try change.apply(to: &ledger)
                } catch FixedFlowEditError.noChanges { }
            } else {
                var plan = Plan(title: name, amount: amount, dueDate: Dates.day(date), frequency: frequency, inflow: inflow,
                                category: category, nature: inflow ? .income : .expense, intoFixedSavings: intoFixedSavings)
                plan.accountID = accountID; plan.installments = installments
                plan.estimated = estimated; plan.autoPay = autoPay; plan.autoPaySince = autoPay ? Dates.day(now) : nil
                plan.yearlyReserveSince = frequency == .yearly ? Dates.day(now) : nil
                let change = ChangeSet(source: "用户操作", reason: "加上账单", items: [.addPlan(plan)])
                try change.apply(to: &ledger)
            }
        }) { dismiss() }
    }
}
