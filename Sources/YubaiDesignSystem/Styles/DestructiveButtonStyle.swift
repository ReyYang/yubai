import SwiftUI

public struct DestructiveButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.fixedSize(horizontal: false, vertical: true).yubaiFont(YubaiFont.destructiveAction)
            .foregroundStyle(YubaiColor.amberInk).frame(maxWidth: .infinity, minHeight: 52)
            .background(configuration.isPressed ? YubaiColor.keyPressed : YubaiColor.card, in: Capsule())
            .contentShape(Capsule())
    }
    public init() {}
}
