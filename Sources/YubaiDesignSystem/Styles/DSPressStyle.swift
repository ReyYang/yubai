import SwiftUI

public struct DSPressStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(DSPressEffect(pressed: configuration.isPressed))
    }
    public init() {}
}

/// The press every tappable block shares: 0.97 while down; under Reduce Motion it dims instead.
/// A modifier, so styles that add their own behaviour (the bill row's hold) read the environment themselves.
public struct DSPressEffect: ViewModifier {
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled
    let pressed: Bool

    public func body(content: Content) -> some View {
        content
            .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin)
            .contentShape(Rectangle())
            .scaleEffect(reduceMotion ? 1 : (pressed ? DSMotion.Press.scale : 1))
            .opacity(reduceMotion && pressed ? DSInteraction.reducedPressOpacity : 1)
            .animation(animationsEnabled ? DSMotion.animation(.press, reduceMotion: reduceMotion, property: .opacity) : nil, value: pressed)
            .sensoryFeedback(DSMotion.Press.haptic, trigger: pressed) { _, pressed in pressed }
    }
    public init(pressed: Bool) { self.pressed = pressed }
}

extension View {
    public func dsPressStyle() -> some View { buttonStyle(DSPressStyle()) }
}
