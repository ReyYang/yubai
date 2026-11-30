import SwiftUI
import Observation
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

/// Monetary form values use the shared large readout and keypad, in the current
/// card. Expanding a row never presents a second sheet above an editor.
private struct MoneyInputFocusKey: EnvironmentKey {
    static let defaultValue = MoneyInputFocus()
}

@Observable private final class MoneyInputFocus { var active: UUID? }
private extension EnvironmentValues {
    var moneyInputFocus: MoneyInputFocus {
        get { self[MoneyInputFocusKey.self] }
        set { self[MoneyInputFocusKey.self] = newValue }
    }
}

struct MoneyInputRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.moneyInputFocus) private var inputFocus
    @Environment(\.dynamicTypeSize) private var textSize
    let title: String
    @Binding var text: String
    var identifier = ""
    var allowNegative = false
    var trailing: AnyView? = nil
    var leadingLabel: AnyView? = nil
    @State private var identity = UUID()
    @State private var keypad = EntryKeypad()
    @State private var selected = true
    private var value: Int64 { (try? Money.parse(text, allowNegative: allowNegative)) ?? 0 }
    private var editing: Bool { inputFocus.active == identity }
    private var hidden: Bool { store.ledger.preferences.hideAmounts && !editing }
    var body: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space8) {
            valueRow
            if editing {
                HStack(alignment: .firstTextBaseline, spacing: YubaiSpace.space8) {
                    Text("¥").yubaiFont(YubaiFont.amountAccount)
                    Text(keypad.groupedResultText).yubaiFont(YubaiFont.entryAmount).fixedSize(horizontal: false, vertical: true)
                    EntryAmountCursor()
                }.accessibilityIdentifier(identifier + "Amount")
                AmountKeypad(keypad: $keypad, amountSelected: $selected,
                             canSave: keypad.amount != nil && (allowNegative || (keypad.amount ?? -1) >= 0),
                             primaryTitle: "好", primaryIdentifier: identifier + "Done", save: { inputFocus.active = nil }, embedded: true)
            }
        }.onChange(of: keypad) { _, value in
            if editing, let amount = value.amount, allowNegative || amount >= 0 { text = Money.input(amount) }
        }.onDisappear { if editing { inputFocus.active = nil } }
    }
    @ViewBuilder private var valueRow: some View {
        if let leadingLabel {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: YubaiSpace.space8)) : AnyLayout(HStackLayout(spacing: YubaiSpace.gapGroup))
            layout {
                leadingLabel.frame(maxWidth: .infinity, alignment: .leading)
                valueButton
            }.frame(minHeight: YubaiSize.rowDouble)
        } else { EntryFormRow(title: title) { valueButton } }
    }
    private var valueButton: some View {
        HStack(spacing: YubaiSpace.space8) {
            Button(action: activate) {
                Text(hidden ? "••••" : "¥ " + AmountLabel.text(value)).yubaiFont(YubaiFont.amount)
                    .fixedSize(horizontal: false, vertical: true).layoutPriority(1).frame(minHeight: YubaiSize.tapMin)
                    .contentShape(Rectangle())
            }.buttonStyle(PressButtonStyle()).accessibilityIdentifier(identifier)
                .accessibilityLabel(title.isEmpty ? "金额" : title).accessibilityValue(hidden ? "金额已隐藏" : AmountLabel.text(value))
            if let trailing { trailing }
        }
    }
    private func activate() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        keypad = EntryKeypad(amount: value); selected = true
        inputFocus.active = editing ? nil : identity
    }
}
