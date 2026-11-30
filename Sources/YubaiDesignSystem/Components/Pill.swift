import SwiftUI

public struct Pill: View {
    public enum Variant { case brand, amber, neutral }
    public var text: String
    public var variant: Variant = .brand
    public var height: CGFloat = YubaiSize.pillHeight
    public var showsDot = true
    var showsChevron = false
    private var ink: Color { switch variant { case .brand: YubaiColor.brandInk; case .amber: YubaiColor.amberInk; case .neutral: YubaiColor.labelMuted } }
    private var background: Color { switch variant { case .brand: YubaiColor.brandTint; case .amber: YubaiColor.amberTint; case .neutral: YubaiColor.raised } }
    public var body: some View {
        HStack(spacing: YubaiSpace.space8) {
            if showsDot { Circle().fill(variant == .amber ? YubaiColor.amberDot : YubaiColor.brandMark).frame(width: 6, height: 6).accessibilityHidden(true) }
            Text(text).yubaiFont(height < YubaiSize.pillHeight ? YubaiFont.meta : YubaiFont.caption)
            if showsChevron { DSIconView(icon: .chevron, size: YubaiFont.meta.size) }
        }.padding(.horizontal, height < YubaiSize.pillHeight ? YubaiSpace.space8 : YubaiSpace.gapGroup)
            .padding(.vertical, YubaiSpace.space4).frame(minHeight: height).foregroundStyle(ink).background(background, in: Capsule()).contentShape(Capsule())
    }
    public init(text: String, variant: Variant = .brand, height: CGFloat = YubaiSize.pillHeight, showsDot: Bool = true, showsChevron: Bool = false) {
        self.text = text
        self.variant = variant
        self.height = height
        self.showsDot = showsDot
        self.showsChevron = showsChevron
    }
}
