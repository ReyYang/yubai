import SwiftUI
import YubaiCore
#if os(iOS)
import UIKit
#endif

/// Shared by quick entry, entry editing and fixed-flow amounts.
public struct AmountKeypad: View {
    @Binding public var keypad: EntryKeypad
    @Binding public var amountSelected: Bool
    public let canSave: Bool
    public let primaryTitle: String
    public let primaryIdentifier: String
    public let save: () -> Void
    public var showsPrimary = true
    public var embedded = false
    var receiptVisible = false
    var receiptDeadline: Date? = nil
    var interaction: () -> Void = {}
    @StateObject private var feedback = AmountKeypadFeedback()
    @ScaledMetric(relativeTo: .headline) private var primaryFontSize = YubaiFont.keypadAction.size
    // Key geometry and digits stay fixed; the primary action scales to fit its key.
    private let keyHeight: CGFloat = 48
    private let rows = [["1", "2", "3", "⌫"], ["4", "5", "6", "+"], ["7", "8", "9", "−"]]

    public init(keypad: Binding<EntryKeypad>, amountSelected: Binding<Bool> = .constant(false), canSave: Bool,
         primaryTitle: String, primaryIdentifier: String, save: @escaping () -> Void, embedded: Bool = false, showsPrimary: Bool = true,
         receiptVisible: Bool = false, receiptDeadline: Date? = nil, interaction: @escaping () -> Void = {}) {
        _keypad = keypad; _amountSelected = amountSelected; self.canSave = canSave
        self.primaryTitle = primaryTitle; self.primaryIdentifier = primaryIdentifier; self.save = save; self.embedded = embedded; self.showsPrimary = showsPrimary
        self.receiptVisible = receiptVisible; self.receiptDeadline = receiptDeadline; self.interaction = interaction
    }
    public var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let keyWidth = max(0, (geometry.size.width - 18) / 4)
                VStack(spacing: 6) {
                    ForEach(rows.indices, id: \.self) { row in
                        HStack(spacing: 6) { ForEach(rows[row], id: \.self) { key in
                            AmountKeypadKey(key: key, keypad: $keypad, amountSelected: $amountSelected, feedback: feedback, height: keyHeight, interaction: interaction)
                                .frame(width: keyWidth)
                        } }
                    }
                    HStack(spacing: 6) {
                        AmountKeypadKey(key: ".", keypad: $keypad, amountSelected: $amountSelected, feedback: feedback, height: keyHeight, interaction: interaction)
                            .frame(width: keyWidth)
                        AmountKeypadKey(key: "0", keypad: $keypad, amountSelected: $amountSelected, feedback: feedback, height: keyHeight, interaction: interaction)
                            .frame(width: showsPrimary ? keyWidth : keyWidth * 3 + 12)
                        if showsPrimary {
                        if receiptVisible {
                            EntrySaveReceipt(deadline: receiptDeadline).frame(width: keyWidth * 2 + 6, height: keyHeight)
                        } else { Button(action: save) {
                            Text(primaryTitle).font(.system(size: min(primaryFontSize, keyHeight - YubaiSpace.space16), weight: YubaiFont.keypadAction.weight))
                                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center).frame(maxWidth: .infinity).frame(height: keyHeight)
                        }.buttonStyle(AmountKeyButtonStyle(primary: true, pressing: { if $0 { feedback.press("记下", accepted: true) } }))
                            .frame(width: keyWidth * 2 + 6).opacity(canSave ? 1 : 0.4).disabled(!canSave)
                            .accessibilityIdentifier(primaryIdentifier)
                        }
                        }
                    }
                }
            }.frame(height: keyHeight * 4 + 6 * 3)
        }.padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 8)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
            .background {
                if !embedded {
                    UnevenRoundedRectangle(topLeadingRadius: YubaiRadius.card, topTrailingRadius: YubaiRadius.card)
                        .fill(YubaiColor.keypadTray).ignoresSafeArea(edges: .bottom)
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel("数字键盘")
            .onAppear { feedback.prepare() }
    }
}

private struct AmountKeypadKey: View {
    let key: String
    @Binding var keypad: EntryKeypad
    @Binding var amountSelected: Bool
    let feedback: AmountKeypadFeedback
    var height: CGFloat = 52
    var interaction: () -> Void = {}
    @State private var holdTask: Task<Void, Never>?
    @State private var deletedOnTouch = false
    private var selected: Bool { keypad.pendingOperator == key }
    var body: some View {
        Button {
            interaction()
            if deletedOnTouch { deletedOnTouch = false; return }
            keypad.press(key, replacingAmount: amountSelected); amountSelected = false
        } label: {
            Group {
                if key == "⌫" { DSIconView(icon: .backspace, size: YubaiFont.amountAccount.size) }
                else { Text(key) }
            }.yubaiFont(YubaiFont.amountAccount, weight: .regular)
                .frame(maxWidth: .infinity).frame(height: height)
        }.buttonStyle(AmountKeyButtonStyle(function: ["⌫", "+", "−"].contains(key), selected: selected, pressing: pressChanged))
            .accessibilityLabel(key == "⌫" ? "删除一位" : key == "+" ? "加" : key == "−" ? "减" : key == "." ? "小数点" : key)
            .accessibilityIdentifier("keypad_" + key).accessibilityAddTraits(selected ? .isSelected : [])
            .onDisappear { holdTask?.cancel() }
    }
    private func pressChanged(_ pressed: Bool) {
        holdTask?.cancel()
        guard pressed else { DispatchQueue.main.async { deletedOnTouch = false }; return }
        interaction()
        deletedOnTouch = false
        var next = keypad; next.press(key, replacingAmount: amountSelected)
        feedback.press(key, accepted: next != keypad)
        guard key == "⌫" else { return }
        deletedOnTouch = true; keypad = next; amountSelected = false
        guard keypad.expression != "0" else { return }
        holdTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            var count = 0
            while !Task.isCancelled {
                keypad.press("⌫"); feedback.deletion(); count += 1
                if keypad.expression == "0" { break }
                do { try await Task.sleep(for: .milliseconds(max(45, 150 - count * 15))) } catch { return }
            }
        }
    }
}

private struct AmountKeyButtonStyle: ButtonStyle {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    var primary = false
    var secondary = false
    var function = false
    var selected = false
    var pressing: (Bool) -> Void = { _ in }
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let fill = primary ? (pressed ? YubaiColor.brandInk : YubaiColor.brand)
            : pressed ? (function ? YubaiColor.keyFnPressed : YubaiColor.keyPressed)
            : selected ? YubaiColor.brandTint : (function ? YubaiColor.keyFn : YubaiColor.key)
        return configuration.label
            .foregroundStyle(primary ? YubaiColor.onBrand : (selected || secondary) ? YubaiColor.brandInk : YubaiColor.label)
            .background(fill, in: RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous))
            .overlay {
                if selected { RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous).strokeBorder(YubaiColor.brand, lineWidth: 1.5) }
            }
            .shadow(color: primary || selected || pressed ? .clear : YubaiColor.shadowKey, radius: 0, x: 0, y: 1)
            .contentShape(RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous))
            .animation(pressed ? nil : DSMotion.animation(.press, reduceMotion: reduceMotion, property: .opacity), value: pressed)
            .onChange(of: pressed) { _, value in pressing(value) }
    }
}

@MainActor private final class AmountKeypadFeedback: ObservableObject {
    #if os(iOS)
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let completion = UINotificationFeedbackGenerator()
    #endif
    func prepare() {
        #if os(iOS)
        light.prepare(); medium.prepare(); rigid.prepare(); completion.prepare()
        #endif
    }
    func press(_ key: String, accepted: Bool) {
        #if os(iOS)
        if !accepted { rigid.impactOccurred(intensity: 0.5); rigid.prepare() }
        else if key == "+" || key == "−" { medium.impactOccurred(); medium.prepare() }
        else { light.impactOccurred(); light.prepare() }
        #endif
    }
    func success() {
        #if os(iOS)
        completion.notificationOccurred(.success); completion.prepare()
        #endif
    }
    func deletion() {
        #if os(iOS)
        light.impactOccurred(); light.prepare()
        #endif
    }
}

private struct EntrySaveReceipt: View {
    let deadline: Date?
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: deadline == nil)) { context in
            Label("已记下", icon: .done, size: YubaiFont.keypadAction.size).yubaiFont(YubaiFont.keypadAction)
                .frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(YubaiColor.brandInk)
                .background {
                    GeometryReader { proxy in
                        YubaiColor.brandTint
                            .overlay(alignment: .leading) {
                                YubaiColor.brand.opacity(0.22)
                                    .frame(width: proxy.size.width * ContinuousEntrySession.receiptFraction(deadline: deadline, at: context.date))
                            }
                    }
                }.clipShape(RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous))
        }.accessibilityElement(children: .ignore).accessibilityLabel("已记下")
            .accessibilityIdentifier("entrySavedReceipt")
    }
}
