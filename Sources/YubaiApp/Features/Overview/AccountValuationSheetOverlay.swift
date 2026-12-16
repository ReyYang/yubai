import SwiftUI
import YubaiCore
import YubaiDesignSystem

enum AccountValuationTarget: Hashable {
    case reconcile(UUID)
    case invest(UUID)

    var accountID: UUID {
        switch self {
        case .reconcile(let id), .invest(let id): id
        }
    }

    var isInvestment: Bool {
        if case .invest = self { return true }
        return false
    }
}

struct AccountValuationSheetOverlay: View {
    let target: AccountValuationTarget
    let account: Account
    @State private var book: Int64
    let close: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var dsReduceMotion
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled
    @State private var motion: EntrySheetMotion
    @State private var keypad: EntryKeypad
    @State private var replace: Bool
    @State private var saved = false
    /// A card can hold money too (溢缴款): typed as a positive balance, never cut to 0 or saved as debt (YHU-34).
    @State private var overpaid: Bool

    init(target: AccountValuationTarget, account: Account, book: Int64, initial: Int64?, close: @escaping () -> Void) {
        self.target = target
        self.account = account
        _book = State(initialValue: book)
        self.close = close
        let amount = initial ?? book
        _motion = State(initialValue: EntrySheetMotion(settled: initial != nil))
        // A credit card is typed as the amount owed and stored negative; one in credit is typed as what it holds.
        let card = account.kind == .credit && !target.isInvestment
        _overpaid = State(initialValue: card && amount > 0)
        let typed = card ? abs(amount) : max(0, amount)
        var keypad = EntryKeypad()
        // A fixture's value arrives as if typed, so the box shows 32,056.40 rather than 32,056.4.
        if initial != nil { for key in Money.editableText(typed) { keypad.press(String(key)) } } else { keypad = EntryKeypad(amount: typed) }
        _keypad = State(initialValue: keypad)
        _replace = State(initialValue: initial == nil)
    }

    private var reduced: Bool { !animationsEnabled || dsReduceMotion }
    private var owes: Bool { !target.isInvestment && account.kind == .credit }
    private var amount: Int64 { (keypad.amount ?? 0) * (owes && !overpaid ? -1 : 1) }
    private var difference: Int64 { amount - book }
    /// A balance that already agrees can be confirmed too: the check is what clears the reminders (YHU-34).
    // Confirming an unchanged value still refreshes the check date, which clears the 14/30-day reminders (YHU-34).
    private var canSave: Bool { !saved && keypad.amount != nil }
    private var applyTitle: String {
        if difference == 0 { return target.isInvestment ? "现值无误" : "余额无误" }
        return target.isInvestment ? "更新" : "记为余额校准"
    }

    var body: some View {
        let _ = OverviewRenderCounts.hit("valuationSheetBody")
        OverviewSheet(title: target.isInvestment ? "更新" + account.name : "核对余额", motion: motion, close: close) {
            VStack(spacing: .zero) {
                if owes {
                    DSSegmented(choices: [(false, "欠款"), (true, "溢缴款")], selection: $overpaid, width: nil,
                                identifier: { $0 ? "reconcileOverpaid" : "reconcileOwed" })
                        .padding(.bottom, DS.Space.s12)
                }
                HStack(spacing: DS.Space.s12) {
                    box(target.isInvestment ? "上次" : "余白记的", value: book, input: false)
                    box(target.isInvestment ? "现在" : "银行 App 里", value: amount, input: true)
                }.padding(.top, DS.Space.s4)
                differenceRow.padding(.top, DS.Space.s16)
                Button(action: save) {
                    Text(applyTitle).dsText(DS.Font.tTitle)
                        .foregroundStyle(DS.Color.onAccent)
                        .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
                        .dsPill(DS.Color.accent)
                        .opacity(canSave ? 1 : OverviewSpec.disabledOpacity)
                }.dsPressStyle().disabled(!canSave)
                    .accessibilityIdentifier(target.isInvestment ? "overviewInvestApply" : "reconcileApply")
                    .padding(.top, OverviewSpec.valuationApplyTop)
            }.padding(.horizontal, DS.Space.s20).padding(.bottom, DS.Space.s12)

            DSKeypad(onKey: press, variant: .digits)
                .frame(height: OverviewSpec.valuationTrayHeight, alignment: .top)
                .background(DS.Color.tray)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(target.isInvestment ? "investmentValuationSheet" : "reconcileSheet")
        .accessibilityAction(.escape) { if !saved { motion.close(reduced: reduced, onClose: close) } }
    }

    private func box(_ label: String, value: Int64, input: Bool) -> some View {
        VStack(alignment: .leading, spacing: OverviewSpec.headingGap) {
            Text(label).dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
            let text = input ? inputText : SettingsDisplay.cny(owes && !overpaid ? -value : value, symbol: true)
            let amountLabel = Text(text)
                .dsText(DS.Font.tTitle).monospacedDigit()
                .foregroundStyle(input ? DS.Color.ink : DS.Color.ink2)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .accessibilityLabel(text)
                .accessibilityIdentifier(input ? "overviewValuationAmount" : "overviewBookAmount")
            if input {
                amountLabel
                    .onTapGesture { replace = true }
                    .accessibilityAction(named: "全选") { replace = true }
            } else {
                amountLabel
            }
        }
        .padding(.horizontal, DS.Space.s12).padding(.vertical, OverviewSpec.valuationBoxVertical)
        .frame(maxWidth: .infinity, minHeight: OverviewSpec.valuationBoxHeight, alignment: .leading)
        .dsSurface(input ? DS.Color.raised : DS.Color.surface, radius: DS.Radius.s)
        .overlay {
            if input {
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                    .strokeBorder(DS.Color.accent, lineWidth: DS.Stroke.focus)
            }
        }
    }

    private var inputText: String {
        SettingsDisplay.typed(replace ? SettingsDisplay.inputMoney(keypad.amount ?? 0) : keypad.groupedText)
    }

    private var differenceRow: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(target.isInvestment ? "涨跌" : "差额").dsText(DS.Font.tLabel)
            Spacer(minLength: DS.Space.s8)
            Text(SettingsDisplay.cnySigned(difference))
                .dsText(OverviewSpec.difference).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .contentTransition(reduced ? .identity : .numericText(value: Double(difference)))
                .animation(DSMotion.animation(.number, reduceMotion: reduced), value: difference)
                .accessibilityLabel(SettingsDisplay.cnySigned(difference))
                .accessibilityIdentifier("overviewValuationDifference")
        }.foregroundStyle(!target.isInvestment && difference != 0 ? DS.Color.warnInk : DS.Color.ink)
    }

    private func press(_ key: String) {
        guard !saved else { return }
        if replace {
            keypad.reset()
            replace = false
        }
        keypad.press(key)
    }

    private func save() {
        guard canSave else { return }
        let now = store.overviewFixture?.now ?? Dates.now
        let actual = amount
        let target = target
        let unchanged = difference == 0
        var adjustment: Entry?
        let ok = store.update(target.isInvestment ? "更新" + account.name : "对余额", entryMotion: false, showToast: false) { ledger in
            switch target {
            case .reconcile(let id):
                adjustment = try Reconciliation.reconcileAccount(&ledger, accountID: id, actualBalance: actual, now: now)
            case .invest(let id):
                try Reconciliation.revalueInvestment(&ledger, accountID: id, newValue: actual, now: now)
            }
        }
        guard ok else { return }
        saved = true
        motion.close(reduced: reduced, sealed: true) {
            close()
            if let adjustment {
                let delta = adjustment.delta(for: target.accountID)
                store.navigation.toast = "已记调整 " + SettingsDisplay.cnySigned(delta)
            } else if unchanged {
                store.navigation.toast = target.isInvestment ? "现值无误" : "余额无误"
            }
        }
    }
}
