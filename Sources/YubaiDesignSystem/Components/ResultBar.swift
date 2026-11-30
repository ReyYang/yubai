import SwiftUI

/// 一行结果：左边标签，右边「a → b」之类的数；不够宽时上下排。可琥珀。
public struct ResultBar: View {
    @Environment(\.dynamicTypeSize) private var textSize
    public let label: String
    public let value: String
    public var amber = false
    public var identifier = ""
    var secondaryValue: String? = nil
    /// 「a → b」两位小数。
    public static func change(_ from: Int64, _ to: Int64, hide: Bool) -> String {
        amount2(from, hide: hide) + " → " + amount2(to, hide: hide)
    }
    public var body: some View {
        Group {
            if textSize.isAccessibilitySize { stacked }
            else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: YubaiSpace.gapGroup) {
                        labelText.fixedSize(); Spacer(minLength: YubaiSpace.space8); valueText.fixedSize()
                    }
                    stacked
                }
            }
        }.padding(.horizontal, YubaiSpace.gapGroup).padding(.vertical, YubaiSpace.space8)
            .frame(maxWidth: .infinity, minHeight: YubaiSize.rowIcon, alignment: .leading)
            .background(amber ? YubaiColor.amberTint : YubaiColor.brandTint, in: RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous))
            .accessibilityElement(children: .combine).accessibilityIdentifier(identifier)
    }
    private var stacked: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space4) {
            labelText
            if textSize.isAccessibilitySize, let secondaryValue {
                numberText(value).fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
                numberText(secondaryValue).fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
            } else { valueText.frame(maxWidth: .infinity, alignment: .trailing) }
        }
    }
    private var labelText: some View {
        Text(label).yubaiFont(YubaiFont.callout).foregroundStyle(amber ? YubaiColor.amberInk : YubaiColor.labelMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
    private var valueText: some View {
        numberText(value + (secondaryValue.map { " · " + $0 } ?? ""))
    }
    private func numberText(_ value: String) -> some View {
        Text(value).yubaiFont(YubaiFont.amountSmall, weight: .semibold).foregroundStyle(amber ? YubaiColor.amberStrong : YubaiColor.brandInk)
            .fixedSize(horizontal: false, vertical: true)
            .yubaiTextLineBox(YubaiFont.amountSmall).layoutPriority(1)
    }
    public init(label: String, value: String, amber: Bool = false, identifier: String = "", secondaryValue: String? = nil) {
        self.label = label
        self.value = value
        self.amber = amber
        self.identifier = identifier
        self.secondaryValue = secondaryValue
    }
}
