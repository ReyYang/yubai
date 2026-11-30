import SwiftUI

public struct EntryTactileButtonStyle: ButtonStyle {
    public var haptic = DSMotion.Press.haptic

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(EntryPressEffect(pressed: configuration.isPressed, haptic: haptic))
    }
    public init(haptic: SensoryFeedback = DSMotion.Press.haptic) {
        self.haptic = haptic
    }
}

public struct EntryPressEffect: ViewModifier {
    public let pressed: Bool
    public let haptic: SensoryFeedback
    @Environment(\.accessibilityReduceMotion) private var reduced

    public func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .scaleEffect(!reduced && pressed ? DSMotion.Press.scale : 1)
            .opacity(reduced && pressed ? DSInteraction.reducedPressOpacity : 1)
            .animation(DSMotion.animation(.press, reduceMotion: reduced, property: .opacity), value: pressed)
            .sensoryFeedback(haptic, trigger: pressed) { _, pressed in pressed }
    }
    public init(pressed: Bool, haptic: SensoryFeedback) {
        self.pressed = pressed
        self.haptic = haptic
    }
}
