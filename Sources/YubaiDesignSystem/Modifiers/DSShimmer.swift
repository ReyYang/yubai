import SwiftUI

private struct DSShimmerValue { var offset: Double }

private struct DSShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var enabled
    func body(content: Content) -> some View {
        if enabled && !(reduceMotionOverride ?? systemReduceMotion) {
            let loop = DSMotion.Loop.shimmer
            content.overlay {
                GeometryReader { geometry in
                    KeyframeAnimator(initialValue: DSShimmerValue(offset: loop.phases[0]), repeating: true) { value in
                        LinearGradient(colors: [.clear, DS.Color.selected, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geometry.size.width)
                            .offset(x: geometry.size.width * CGFloat(value.offset))
                    } keyframes: { _ in
                        KeyframeTrack(\.offset) {
                            SpringKeyframe(loop.phases[1], spring: loop.spring, startVelocity: 0)
                            SpringKeyframe(loop.phases[1], duration: loop.hold, spring: loop.spring, startVelocity: 0)
                            MoveKeyframe(loop.phases[0])
                            SpringKeyframe(loop.phases[0], duration: loop.hold, spring: loop.spring, startVelocity: 0)
                        }
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }.clipped()
        } else { content }
    }
}

extension View {
    public func dsShimmer() -> some View { modifier(DSShimmer()) }
}
