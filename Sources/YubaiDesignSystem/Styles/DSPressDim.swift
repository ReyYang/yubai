import SwiftUI

/// The older buttons' press: 0.75 opacity while down. Reads Reduce Motion itself, so any style can apply it.
public struct DSPressDim: ViewModifier {
    @Environment(\.dsReduceMotion) private var reduceMotion
    let pressed: Bool

    public func body(content: Content) -> some View {
        content.opacity(pressed ? 0.75 : 1)
            .animation(DSMotion.animation(.pressDim, reduceMotion: reduceMotion, property: .opacity), value: pressed)
    }
    public init(pressed: Bool) { self.pressed = pressed }
}
