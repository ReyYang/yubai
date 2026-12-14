import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// 添加账户 (YHU-18 K10 / K20): a pushed page. Type tiles, the name on the system keyboard, the balance on the
/// 3×4 keypad; both rise into the same bottom slot, so moving between them moves nothing on the page.
struct AccountAddPage: View {
    let onboarding: Bool
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var type: AccountType
    @State private var name: String
    @State private var balance = SlotAmount()
    @State private var loaded = false
    @FocusState private var nameFocused: Bool
    @State private var problem: AccountFormCheck.Problem?
    @State private var pulse = 0
    @AccessibilityFocusState private var problemFocus: AccountFormCheck.Field?

    init(type: AccountType = .debit, onboarding: Bool = false) {
        self.onboarding = onboarding
        _type = State(initialValue: type)
        _name = State(initialValue: type.defaultName)
    }

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        FormPage(title: "添加账户", action: "加上", enabled: problem == nil && !clean.isEmpty,
                 dirty: clean != type.defaultName || (balance.amount ?? 0) != 0,
                 identifier: "accountAddPage", actionIdentifier: "saveAccount", save: save) {
            DSTypeGrid(items: AccountType.gridItems, selection: type.rawValue) { id in
                guard let next = AccountType(rawValue: id) else { return }
                if name.isEmpty || AccountType.allCases.contains(where: { $0.defaultName == name }) { name = next.defaultName }
                type = next
            }
            FormFieldBox(active: nameFocused) {
                DSInlineTextField(title: "名称", text: $name, autoFocus: false, embedded: true)
                    .focused($nameFocused)
                    .accessibilityIdentifier("accountName")
                    .accessibilityFocused($problemFocus, equals: .name)
            }
            .fieldProblem(problem?.field == .name ? problem?.message : nil, trigger: problem?.field == .name ? pulse : 0)
            .padding(.top, SettingsSpec.chipsTop)
            Button { nameFocused = false } label: {
                FormFieldBox(active: !nameFocused, minHeight: SettingsSpec.balanceBox) {
                    VStack(alignment: .leading, spacing: OverviewSpec.headingGap) {
                        Text(type.balanceLabel).dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                        Text(balance.text)
                            .dsText(DS.Font.nSpineLg).foregroundStyle(DS.Color.ink).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                            .accessibilityIdentifier("accountBalance")
                    }
                    .padding(.vertical, SettingsSpec.balanceTop)
                }
                .contentShape(Rectangle())
            }
            .dsPressStyle()
            .accessibilityElement(children: .combine)
            .accessibilityFocused($problemFocus, equals: .balance)
            .fieldProblem(problem?.field == .balance ? problem?.message : nil, trigger: problem?.field == .balance ? pulse : 0)
            .padding(.top, SettingsSpec.balanceTop)
        }
        .keypadSlot(active: !nameFocused) { balance.press($0) }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if onboarding, let draft = store.navigation.onboarding.accounts.first(where: { $0.type == type && $0.id == store.navigation.onboarding.editing }) {
                name = draft.name; balance = SlotAmount(draft.amount)
            }
            if let fixture = store.settingsFixture?.accountAdd { name = fixture.name; balance = SlotAmount(fixture.amount) }
        }
        // Changing the marked row clears it at once; leaving the name row checks it.
        .onChange(of: name) { _, _ in if problem?.field == .name { problem = nil } }
        .onChange(of: balance) { _, _ in if problem?.field == .balance { problem = nil } }
        .onChange(of: nameFocused) { _, focused in
            guard !focused, problem == nil, let found = nameProblem(name) else { return }
            mark(found)
        }
    }

    /// 首次打开 checks against the other cards (picked or not; this card's own when editing it), the rest against the ledger.
    private func nameProblem(_ name: String) -> AccountFormCheck.Problem? {
        onboarding ? AccountFormCheck.nameProblem(name, among: store.navigation.onboarding.names(except: store.navigation.onboarding.editing))
                   : AccountFormCheck.nameProblem(name, in: store.ledger.current)
    }

    /// Marks the topmost problem row: border, reason, one shake, VoiceOver lands on it.
    private func mark(_ found: AccountFormCheck.Problem) {
        problem = found; pulse &+= 1; problemFocus = found.field
        AccessibilityNotification.Announcement((found.field == .name ? "名称，" : type.balanceLabel + "，") + found.message).post()
    }

    private func save() {
        let amount = balance.amount ?? 0
        guard !clean.isEmpty else { return }
        if let found = nameProblem(clean) ?? AccountFormCheck.balanceProblem(amount) { mark(found); return }
        if onboarding {
            store.navigation.onboarding.upsert(OnboardingAccount(type: type, name: clean, amount: amount, selected: true))
            dismiss(); return
        }
        let draft = Accounts.Draft(name: clean, kind: type.kind, balance: type == .credit ? -amount : amount)
        if store.update("添加账户", entryMotion: false, { try Accounts.add(draft, in: &$0, now: store.ledger.financialNow) }) { dismiss() }
    }
}
