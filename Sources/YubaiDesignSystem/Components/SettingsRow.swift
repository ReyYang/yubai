import SwiftUI

public struct SettingsRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    public let title: String
    public var detail: String? = nil
    public var chevron = true
    public var body: some View {
        HStack(spacing: YubaiSpace.gapGroup) {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: YubaiSpace.space4)) : AnyLayout(HStackLayout(spacing: YubaiSpace.space8))
            layout {
                Text(title).yubaiFont(YubaiFont.body).fixedSize(horizontal: false, vertical: true)
                if !textSize.isAccessibilitySize { Spacer(minLength: YubaiSpace.space8) }
                if let detail { Text(detail).yubaiFont(YubaiFont.callout).foregroundStyle(YubaiColor.labelSecondary).fixedSize(horizontal: false, vertical: true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if chevron { DSIconView(icon: .chevron, size: YubaiFont.meta.size, color: YubaiColor.labelSecondary) }
        }.frame(minHeight: YubaiSize.buttonHeight).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
    public init(title: String, detail: String? = nil, chevron: Bool = true) {
        self.title = title
        self.detail = detail
        self.chevron = chevron
    }
}
