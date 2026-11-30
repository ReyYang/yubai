import SwiftUI

public struct PrimaryButtonStyle: ButtonStyle {
    public var compact = false
    /// Disabled keeps the capsule, muted: never brand green, never a bare label.
    var disabledBackground = YubaiColor.neutralSoft
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.fixedSize(horizontal: false, vertical: true).yubaiFont(compact ? YubaiFont.callout : YubaiFont.button)
            .padding(.horizontal, compact ? YubaiSpace.space16 : YubaiSpace.gapSection).padding(.vertical, compact ? YubaiSpace.space8 : YubaiSpace.gapGroup)
            .frame(maxWidth: .infinity, minHeight: compact ? YubaiSize.rowIcon : YubaiSize.buttonHeight)
            .foregroundStyle(isEnabled ? YubaiColor.onBrand : YubaiColor.labelSecondary)
            .background(isEnabled ? YubaiColor.brand : disabledBackground, in: Capsule()).yubaiHitTarget().contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1).animation(DSMotion.animation(.pressDim, reduceMotion: reduceMotion, property: .opacity), value: configuration.isPressed)
    }
    public init(compact: Bool = false, disabledBackground: Color = YubaiColor.neutralSoft) {
        self.compact = compact
        self.disabledBackground = disabledBackground
    }
}
