import SwiftUI

/// Header glyphs keep a 40pt circle and a 44pt hit target at every text size.
public struct HeaderIconButton<Icon: View>: View {
    public let action: () -> Void
    public let icon: (CGFloat) -> Icon
    public init(action: @escaping () -> Void, @ViewBuilder icon: @escaping (CGFloat) -> Icon) {
        self.action = action; self.icon = icon
    }
    public var body: some View {
        let iconSize = YubaiSize.headerIcon
        let side = YubaiSize.iconButton
        Button(action: action) {
            icon(iconSize).accessibilityHidden(true)
                .frame(width: side, height: side).controlSurface(in: Circle())
                .yubaiHitTarget()
        }.buttonStyle(PressButtonStyle())
    }
}
