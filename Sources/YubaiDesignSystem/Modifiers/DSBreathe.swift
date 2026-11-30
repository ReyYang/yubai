import SwiftUI

private struct DSBreathe: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var enabled
    func body(content: Content) -> some View {
        if enabled && !(reduceMotionOverride ?? systemReduceMotion) {
            PhaseAnimator(DSMotion.Loop.breathe.phases) { phase in
                content.opacity(phase)
            } animation: { _ in DSMotion.Loop.breathe.animation }
        } else { content }
    }
}

extension View {
    public func dsBreathe() -> some View { modifier(DSBreathe()) }
}
