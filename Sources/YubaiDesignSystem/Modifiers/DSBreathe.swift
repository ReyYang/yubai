import SwiftUI

private struct DSBreathe: ViewModifier {
    @Environment(\.dsReduceMotion) private var dsReduceMotion
    @Environment(\.dsAnimationsEnabled) private var enabled
    func body(content: Content) -> some View {
        if enabled && !dsReduceMotion {
            PhaseAnimator(DSMotion.Loop.breathe.phases) { phase in
                content.opacity(phase)
            } animation: { _ in DSMotion.Loop.breathe.animation }
        } else { content }
    }
}

extension View {
    public func dsBreathe() -> some View { modifier(DSBreathe()) }
}
