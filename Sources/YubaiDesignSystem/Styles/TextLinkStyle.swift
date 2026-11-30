import SwiftUI

/// Small, unfilled links share a target inside the button, never outside it.
/// Font and colour belong to the label; this changes only the transparent area.
public struct TextLinkStyle: ButtonStyle {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    public var alignment: Alignment = .center
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.fixedSize(horizontal: false, vertical: true)
            .yubaiHitTarget(alignment: alignment)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(DSMotion.animation(.pressDim, reduceMotion: reduceMotion, property: .opacity), value: configuration.isPressed)
    }
    public init(alignment: Alignment = .center) {
        self.alignment = alignment
    }
}
