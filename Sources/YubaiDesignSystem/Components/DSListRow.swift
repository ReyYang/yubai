import SwiftUI

public struct DSInlineTag {
    public enum Tone { case warning, positive, quiet }
    public let title: String
    public var tone: Tone = .warning
    public init(title: String, tone: Tone = .warning) {
        self.title = title
        self.tone = tone
    }
}

public struct DSListRow: View {
    public let icon: DS.Icon?
    public let name: String
    public let amount: String
    public var detail: String? = nil
    public var tag: DSInlineTag? = nil
    public var separator = true

    public var amountColor = DS.Color.ink

    public struct Inline {
        public let date: String
        public var swatch: Color? = nil
        public init(date: String, swatch: Color? = nil) {
            self.date = date
            self.swatch = swatch
        }
    }
    public var inline: Inline? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    public var body: some View {
        if let inline {
            inlineContent(inline)
        } else {
            standardContent
        }
    }

    /// From AX1 up: name and amount on line one, the amount at full size and never cut;
    /// the name and the detail wrap, and the row grows with them.
    private var standardContent: some View {
        let large = typeSize >= .accessibility1
        return VStack(alignment: .leading, spacing: HomeSpec.heroLabelGap) {
            HStack(alignment: large ? .firstTextBaseline : .center, spacing: DS.Space.s12) {
                if let icon { DSIconView(icon: icon, size: DS.Size.icon, color: DS.Color.iconQuiet) }
                HStack(alignment: large ? .firstTextBaseline : .center, spacing: HomeSpec.gap6) {
                    Text(name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2).lineLimit(large ? nil : 1)
                    if let tag {
                        Text(tag.title).dsText(DS.Font.tTag)
                            .foregroundStyle(tag.tone == .warning ? DS.Color.warnInk : tag.tone == .positive ? DS.Color.accentInk : DS.Color.ink3)
                            .padding(.horizontal, HomeSpec.gap6)
                            .dsPill(tag.tone == .warning ? DS.Color.warnSoft : tag.tone == .positive ? DS.Color.accentSoft : DS.Color.surface)
                            .fixedSize()
                    }
                }.dsFillWidth()
                if large {
                    Text(amount).dsText(DS.Font.nSpine).foregroundStyle(amountColor).fixedSize()
                } else {
                    Text(amount).dsText(DS.Font.nSpine).foregroundStyle(amountColor)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).layoutPriority(1)
                }
            }
            if let detail {
                Text(detail).lineLimit(large ? nil : 1)
                    .dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                    .padding(.leading, DS.Size.icon + DS.Space.s12)
            }
        }
        .padding(.vertical, large ? DS.Space.s8 : .zero)
        .frame(minHeight: detail == nil ? DS.Size.rowBill : DS.Size.rowBill2)
        .dsFillWidth()
        .overlay(alignment: .top) {
            if separator {
                Rectangle().fill(DS.Color.separator).frame(height: DS.Stroke.hairline)
                    .padding(.leading, DS.Size.icon + DS.Space.s12)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func inlineContent(_ presentation: Inline) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.s4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: OverviewSpec.legendGap))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: OverviewSpec.legendGap) {
                if let swatch = presentation.swatch {
                    DSOverviewSwatch(color: swatch).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] }
                }
                Text(name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2).lineLimit(stacked ? nil : 1)
            }
            HStack(alignment: .firstTextBaseline, spacing: OverviewSpec.legendGap) {
                Text(presentation.date).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
                Spacer(minLength: .zero)
                Text(amount).dsText(DS.Font.nSpine).foregroundStyle(amountColor)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).layoutPriority(1)
            }
        }
        .padding(.vertical, stacked ? DS.Space.s4 : .zero)
        .frame(minHeight: DS.Size.rowBill)
        .overlay(alignment: .top) {
            if separator { DS.Color.separator.frame(height: DS.Stroke.hairline) }
        }
        .accessibilityElement(children: .combine)
    }
    public init(icon: DS.Icon?, name: String, amount: String, detail: String? = nil, tag: DSInlineTag? = nil, separator: Bool = true, amountColor: Color = DS.Color.ink, inline: Inline? = nil) {
        self.icon = icon
        self.name = name
        self.amount = amount
        self.detail = detail
        self.tag = tag
        self.separator = separator
        self.amountColor = amountColor
        self.inline = inline
    }
}
