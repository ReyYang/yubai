import SwiftUI

public struct SecondaryButtonStyle: ButtonStyle {
    public var background = YubaiColor.card
    public var compact = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.yubaiFont(compact ? YubaiFont.callout : YubaiFont.button, weight: .regular)
            .padding(.horizontal, compact ? YubaiSpace.space16 : YubaiSpace.gapSection).padding(.vertical, compact ? YubaiSpace.space8 : YubaiSpace.gapGroup)
            .frame(maxWidth: .infinity, minHeight: compact ? YubaiSize.rowIcon : YubaiSize.buttonHeight)
            .foregroundStyle(isEnabled ? YubaiColor.label : YubaiColor.labelSecondary)
            .background(isEnabled ? background : Color.clear, in: Capsule())
            // The fill alone matches card/paperSheet in Dark Mode; the rim keeps the capsule.
            .overlay { if isEnabled { Capsule().strokeBorder(YubaiColor.separator, lineWidth: YubaiSize.separator) } }
            .yubaiHitTarget().contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1).animation(DSMotion.animation(.pressDim, reduceMotion: reduceMotion, property: .opacity), value: configuration.isPressed)
    }
    public init(background: Color = YubaiColor.card, compact: Bool = false) {
        self.background = background
        self.compact = compact
    }
}
