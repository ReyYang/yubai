import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

/// YHU-18 键盘槽位: amounts use the self-drawn keypad, text uses the system keyboard, and both rise into
/// one slot at the bottom of the page. The slot is as tall as this device's system keyboard (the last one
/// seen; the tray height until one has been), so switching between a name and an amount moves nothing.
enum KeyboardSlot {
    /// The system keyboard's last height, home indicator included.
    @MainActor static var measured: CGFloat?

    @MainActor static var height: CGFloat { max(measured ?? .zero, OverviewSpec.valuationTrayHeight) }

    /// The slot above the home indicator, for a page that keeps its safe area.
    @MainActor static var heightAboveHomeIndicator: CGFloat { max(.zero, height - bottomInset) }

    @MainActor static var bottomInset: CGFloat {
        #if os(iOS)
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        return window?.safeAreaInsets.bottom ?? .zero
        #else
        return .zero
        #endif
    }
}

/// Measures the system keyboard each time it rises, so the self-drawn keypad can take the same height.
struct KeyboardSlotMeasure: ViewModifier {
    @State private var revision = 0

    func body(content: Content) -> some View {
        #if os(iOS)
        content.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, frame.height > .zero else { return }
            if KeyboardSlot.measured != frame.height { KeyboardSlot.measured = frame.height; revision &+= 1 }
        }
        #else
        content
        #endif
    }
}

/// How far the system keyboard covers a view that ignores it, above the home indicator; zero while it is down.
/// For a sheet that keeps its height while the keyboard rises over its foot.
struct KeyboardCover: ViewModifier {
    @Binding var height: CGFloat
    @Environment(\.dsReduceMotion) private var reduced

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.height }.first ?? frame.maxY
                let covered = max(.zero, screen - frame.minY - KeyboardSlot.bottomInset)
                withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { height = covered }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { height = .zero }
            }
            .modifier(KeyboardSlotMeasure())
        #else
        content
        #endif
    }
}

/// The digits keypad in the slot, on the page's bottom edge. While a text field has the system keyboard,
/// `active` is false: the keypad sinks as the keyboard rises into the same height, and the page stays put.
struct KeypadSlot: ViewModifier {
    let active: Bool
    let onKey: (String) -> Void
    @Environment(\.dsReduceMotion) private var reduced

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: .zero) {
                if active {
                    DSKeypad(onKey: onKey, variant: .digits)
                        .frame(minHeight: KeyboardSlot.heightAboveHomeIndicator, alignment: .top)
                        .background(DS.Color.tray.ignoresSafeArea(edges: .bottom))
                        .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .accessibilityElement(children: .contain).accessibilityIdentifier("keypadSlot")
                }
            }
            .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: active)
            .modifier(KeyboardSlotMeasure())
    }
}

extension View {
    func keypadSlot(active: Bool, onKey: @escaping (String) -> Void) -> some View {
        modifier(KeypadSlot(active: active, onKey: onKey))
    }
}

/// One amount typed on the slot's keypad: the first key replaces what was there, as a selected text field would.
struct SlotAmount: Equatable {
    var keypad = EntryKeypad()
    var replace = true

    init(_ cents: Int64? = nil) {
        keypad = cents.map { $0 > 0 ? EntryKeypad(amount: $0) : EntryKeypad() } ?? EntryKeypad()
        replace = true
    }

    var amount: Int64? { keypad.amount }

    /// What the box shows: the amount as it would be kept, or the digits as typed.
    @MainActor var text: String {
        SettingsDisplay.typed(replace ? SettingsDisplay.inputMoney(keypad.amount ?? 0) : keypad.groupedText)
    }

    mutating func press(_ key: String) {
        if replace { keypad.reset(); replace = false }
        keypad.press(key)
    }
}
