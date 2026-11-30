import SwiftUI

public struct DSPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin)
            .contentShape(Rectangle())
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? DSMotion.Press.scale : 1))
            .opacity(reduceMotion && configuration.isPressed ? DSInteraction.reducedPressOpacity : 1)
            .animation(animationsEnabled ? (reduceMotion ? DSMotion.reduceMotionAnimation : DSMotion.Press.animation) : nil, value: configuration.isPressed)
            .sensoryFeedback(DSMotion.Press.haptic, trigger: configuration.isPressed) { _, pressed in pressed }
    }
    public init() {}
}

extension View {
    public func dsPressStyle() -> some View { buttonStyle(DSPressStyle()) }
}
