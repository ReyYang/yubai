import SwiftUI

private struct DSRowEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var enabled
    @State private var appeared = false
    let index: Int
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    private var visible: Bool { appeared || !enabled }

    func body(content: Content) -> some View {
        let role = DSMotion.Role.rowEnter
        let delay = Double(max(0, index)) * role.staggerDelay
        content.opacity(visible ? 1 : 0)
            .animation(enabled ? DSMotion.animation(role, reduceMotion: reduceMotion, property: .opacity)?.delay(delay) : nil, value: visible)
            .offset(y: reduceMotion || visible ? 0 : role.offsetY)
            .animation(enabled ? DSMotion.animation(role, reduceMotion: reduceMotion)?.delay(delay) : nil, value: visible)
            .onAppear { if !appeared { appeared = true } }
    }
}

extension View {
    public func dsRowEnter(index: Int) -> some View { modifier(DSRowEntrance(index: index)) }
}
