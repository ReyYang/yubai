import SwiftUI
#if os(iOS)
import UIKit
#endif

public struct HomeEntryPill: View {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    @State private var pressed = false
    public let title: String
    public let action: () -> Void
    public let quick: () -> Void
    public var body: some View {
        HStack(spacing: YubaiSpace.space8) {
            DSIconView(icon: .add, size: YubaiFont.tabIcon.size)
            Text(title).yubaiFont(YubaiFont.fieldValue, weight: .semibold)
        }.foregroundStyle(YubaiColor.onBrand)
            .padding(.leading, YubaiSpace.space22).padding(.trailing, YubaiSpace.space28)
            .padding(.vertical, YubaiSpace.space8).frame(minHeight: YubaiSize.homeEntryPillHeight)
            .background { Capsule().fill(YubaiColor.brand).yubaiShadow(YubaiShadow.ask) }
            .contentShape(Capsule())
            #if os(iOS)
            .opacity(pressed ? 0.75 : 1)
            .animation(DSMotion.animation(pressed ? .pressDim : .popIn, reduceMotion: reduceMotion, property: .opacity), value: pressed)
            .accessibilityHidden(true)
            .overlay {
                // The pill's core hold shortcut wins at every text size. Only
                // tabs use the system viewer, whose gesture owns a long press.
                HomeEntryPillControl(title: title, pressed: $pressed, action: action, quick: quick)
            }
            #else
            .gesture(LongPressGesture(minimumDuration: 0.4).exclusively(before: TapGesture()).onEnded { result in
                switch result { case .first: quick(); case .second: action() }
            })
            .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel(title).accessibilityIdentifier("addEntry")
            .accessibilityAction(.default, action).accessibilityAction(named: "常用", quick)
            #endif
            .dynamicTypeSize(...YubaiFont.floatingChromeCeiling)
    }
    public init(title: String, action: @escaping () -> Void, quick: @escaping () -> Void) {
        self.title = title
        self.action = action
        self.quick = quick
    }
}

#if os(iOS)
/// One native control owns tap and hold. The hold cancels the button's touch
/// before release, so neither the entry action nor a scroll behind it can win.
private struct HomeEntryPillControl: UIViewRepresentable {
    let title: String
    @Binding var pressed: Bool
    let action: () -> Void
    let quick: () -> Void
    func makeUIView(context: Context) -> Control { Control() }
    func updateUIView(_ view: Control, context: Context) {
        view.action = action; view.quick = quick; view.pressed = $pressed
        view.accessibilityLabel = title; view.accessibilityIdentifier = "addEntry"
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Control, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
    final class Control: UIButton {
        var action: (() -> Void)?
        var quick: (() -> Void)?
        var pressed: Binding<Bool>?
        private let hold = UILongPressGestureRecognizer()
        override var isHighlighted: Bool {
            didSet { if oldValue != isHighlighted { pressed?.wrappedValue = isHighlighted } }
        }
        init() {
            super.init(frame: .zero)
            backgroundColor = .clear
            addTarget(self, action: #selector(tap), for: .touchUpInside)
            hold.addTarget(self, action: #selector(held(_:)))
            hold.minimumPressDuration = 0.4; hold.cancelsTouchesInView = true
            // Let short taps reach UIButton on release. Deferring touch-up to
            // the recognizer lets a SwiftUI layout update cancel that tap.
            hold.delaysTouchesBegan = false; hold.delaysTouchesEnded = false
            addGestureRecognizer(hold)
            accessibilityCustomActions = [UIAccessibilityCustomAction(name: "常用", target: self, selector: #selector(accessibleQuick))]
        }
        required init?(coder: NSCoder) { fatalError() }
        @objc private func tap() { isHighlighted = false; action?() }
        @objc private func held(_ gesture: UILongPressGestureRecognizer) {
            if gesture.state == .began { isHighlighted = false; quick?() }
        }
        override func accessibilityActivate() -> Bool { tap(); return true }
        @objc private func accessibleQuick() -> Bool { quick?(); return true }
    }
}
#endif
