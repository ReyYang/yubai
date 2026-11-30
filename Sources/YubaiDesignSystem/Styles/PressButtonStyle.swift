import SwiftUI

public struct PressButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.fixedSize(horizontal: false, vertical: true)
            .yubaiHitTarget(alignment: .center)
            .modifier(DSPressDim(pressed: configuration.isPressed))
    }
    public init() {}
}
