import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Measure uncompressed content independently of the presented height. Keeping
/// the keypad in the same VStack avoids the safe-area-inset/detent feedback
/// loop that reduced a sheet to just its keypad on the simulator.
struct KeypadSheet<Content: View, Footer: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var contentHeight: CGFloat = YubaiSize.sheet440
    @State private var footerHeight: CGFloat = YubaiSize.keypadHeight
    @State private var inputSession = RowInputSession()
    @State private var editingHeight: CGFloat?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content().fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, YubaiSpace.insetPage)
                    .padding(.bottom, YubaiSpace.gapGroup)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .deferredGeometryChange(for: CGFloat.self, of: { $0.size.height }) { if TextInputMetrics.changed(from: contentHeight, to: $0) { contentHeight = $0 } }
            }.scrollBounceBehavior(.basedOnSize).modifier(ScrollContentViewport())
            // Keep both subtrees mounted. A focus change must not recreate an
            // editor or change the sheet's selected height beneath UIKit.
            // Hide the collapsed footer without clipping the tray's safe-area fill.
            footer().fixedSize(horizontal: false, vertical: true)
                .deferredGeometryChange(for: CGFloat.self, of: { $0.size.height }) { if TextInputMetrics.changed(from: footerHeight, to: $0) { footerHeight = $0 } }
                .frame(height: inputSession.isEditing ? 0 : nil)
                .opacity(inputSession.isEditing ? 0 : 1)
                .allowsHitTesting(!inputSession.isEditing).accessibilityHidden(inputSession.isEditing)
                .accessibilityElement(children: .contain).accessibilityIdentifier("fixedBottomBar")
        }.environment(\.yubaiRowInputSession, inputSession)
            .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(editingHeight ?? contentHeight + footerHeight), .large])
            .accessibilityElement(children: .contain)
            .onChange(of: inputSession.isEditing) { _, editing in
                editingHeight = editing ? contentHeight + footerHeight : nil
            }
            .surfacePresentations()
    }
}

struct AmountEntrySheet<Accessory: View>: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let title: String
    var subtitle: String? = nil
    var presets: [AmountPreset] = []
    @Binding var keypad: EntryKeypad
    var rows: [AmountSheetRow] = []
    let primaryTitle: String
    var primaryIdentifier = "amountSheetDone"
    var canSave = true
    var primaryAboveKeypad = false
    var counting = false
    var cancel: (() -> Void)? = nil
    let save: () -> Void
    let accessory: Accessory
    @State private var selected: Bool

    init(title: String, subtitle: String? = nil, presets: [AmountPreset] = [], keypad: Binding<EntryKeypad>,
         rows: [AmountSheetRow] = [], primaryTitle: String, primaryIdentifier: String = "amountSheetDone",
         canSave: Bool = true, startsSelected: Bool = true, primaryAboveKeypad: Bool = false, counting: Bool = false, cancel: (() -> Void)? = nil, save: @escaping () -> Void,
         @ViewBuilder accessory: () -> Accessory) {
        self.title = title; self.subtitle = subtitle; self.presets = presets; _keypad = keypad; self.rows = Array(rows.prefix(2))
        self.primaryTitle = primaryTitle; self.primaryIdentifier = primaryIdentifier; self.canSave = canSave; self.primaryAboveKeypad = primaryAboveKeypad
        self.counting = counting; self.cancel = cancel; self.save = save; self.accessory = accessory()
        _selected = State(initialValue: startsSelected)
    }
    var body: some View {
        KeypadSheet {
            VStack(alignment: .leading, spacing: YubaiSpace.gapGroup) {
                header
                if !presets.isEmpty { presetRow }
                amountDisplay
                ForEach(rows) { row in ResultBar(label: row.label, value: row.value, amber: row.amber) }
                accessory
            }
        } footer: {
                VStack(spacing: YubaiSpace.none) {
                    if primaryAboveKeypad {
                        Button(primaryTitle, action: save).buttonStyle(PrimaryButtonStyle())
                            .disabled(!canSave).accessibilityIdentifier(primaryIdentifier)
                            .padding(.horizontal, YubaiSpace.insetPage).padding(.bottom, YubaiSpace.gapGroup)
                    }
                    AmountKeypad(keypad: $keypad, amountSelected: $selected, canSave: canSave,
                                 primaryTitle: primaryTitle, primaryIdentifier: primaryIdentifier, save: save, showsPrimary: !primaryAboveKeypad)
                }.accessibilityElement(children: .contain)
        }
            .accessibilityElement(children: .contain)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
    }
    private var header: some View {
        AmountSheetHeader(title: title, subtitle: subtitle, cancel: { if let cancel { cancel() } else { dismiss() } })
    }
    private var presetRow: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: YubaiSpace.space8)) : AnyLayout(HStackLayout(spacing: YubaiSpace.space8))
        return layout { ForEach(presets) { preset in presetButton(preset) } }
    }
    private func presetButton(_ preset: AmountPreset) -> some View {
        let on = keypad.amount == preset.amount
        return Button {
            keypad = EntryKeypad(amount: preset.amount); selected = true
        } label: {
            VStack(alignment: .leading, spacing: YubaiSpace.space2) {
                Text(preset.title).yubaiFont(YubaiFont.caption)
                Text(amount2(preset.amount, hide: store.ledger.preferences.hideAmounts)).yubaiFont(YubaiFont.amountSummary)
            }.foregroundStyle(on ? YubaiColor.raised : YubaiColor.label)
                .padding(.horizontal, YubaiSpace.gapGroup).padding(.vertical, YubaiSpace.space8)
                .frame(maxWidth: .infinity, minHeight: YubaiSize.tapMin, alignment: .leading)
                .background(on ? YubaiColor.label : YubaiColor.card, in: RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous))
        }.buttonStyle(PressButtonStyle()).accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier(preset.identifier)
    }
    private var amountDisplay: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.none) {
            if let expression = keypad.expressionText {
                Text(expression).yubaiFont(YubaiFont.amount).foregroundStyle(YubaiColor.labelSecondary).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("entryKeypadExpression")
            }
            HStack(alignment: .firstTextBaseline, spacing: YubaiSpace.space8) {
                if primaryAboveKeypad { Spacer(minLength: 0) }
                if !counting { Text("¥").yubaiFont(YubaiFont.amountAccount).foregroundStyle(YubaiColor.labelSecondary) }
                Text(counting ? "\((keypad.amount ?? 0) / 100) 次" : keypad.groupedResultText).yubaiFont(YubaiFont.entryAmount)
                    .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                    .padding(.horizontal, 6)
                if !primaryAboveKeypad { EntryAmountCursor() }
                Spacer(minLength: 0)
            }.frame(minHeight: YubaiSize.rowDouble)
        }.accessibilityElement(children: .ignore).accessibilityLabel(counting ? "次数" : "金额").accessibilityValue(counting ? "\((keypad.amount ?? 0) / 100) 次" : keypad.resultText)
            .accessibilityIdentifier("amountSheetAmount")
    }
}

extension AmountEntrySheet where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil, presets: [AmountPreset] = [], keypad: Binding<EntryKeypad>,
         rows: [AmountSheetRow] = [], primaryTitle: String, primaryIdentifier: String = "amountSheetDone",
         canSave: Bool = true, startsSelected: Bool = true, primaryAboveKeypad: Bool = false, counting: Bool = false, cancel: (() -> Void)? = nil, save: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, presets: presets, keypad: keypad, rows: rows, primaryTitle: primaryTitle,
                  primaryIdentifier: primaryIdentifier, canSave: canSave, startsSelected: startsSelected, primaryAboveKeypad: primaryAboveKeypad, counting: counting, cancel: cancel,
                  save: save) { EmptyView() }
    }
}
