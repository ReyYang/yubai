import SwiftUI

public struct DSOverviewLegendRow: View {
    public let name: String
    public let amount: String
    public let color: Color
    public let share: String?
    public let delta: String?
    public let isAnomaly: Bool
    public var isDrill = false
    /// 全景图例: four columns 10 / 1fr / 56 / 92 on one 48 pt line.
    public var grid = false
    @Environment(\.dynamicTypeSize) private var typeSize

    public var body: some View {
        if grid && !typeSize.isAccessibilitySize { gridRow } else { flowRow }
    }

    private var gridRow: some View {
        HStack(spacing: OverviewSpec.legendGridGap) {
            DSOverviewSwatch(color: color)
            HStack(alignment: .firstTextBaseline, spacing: OverviewSpec.legendNameGap) {
                Text(name).dsText(DS.Font.tBody).fontWeight(isAnomaly ? .semibold : .regular)
                    .foregroundStyle(isAnomaly ? DS.Color.warnInk : DS.Color.ink2).lineLimit(1)
                if let share {
                    Text(share).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3).fixedSize()
                }
            }.dsFillWidth()
            Text(delta ?? "").dsText(DS.Font.tCaption).monospacedDigit()
                .foregroundStyle(isAnomaly ? DS.Color.warnInk : DS.Color.ink3).lineLimit(1)
                // xxxLarge still uses the grid: 「+120%」 shrinks to its column rather than cut off.
                .minimumScaleFactor(HomeSpec.numberMinimumScale)
                .frame(width: OverviewSpec.legendDeltaColumn, alignment: .trailing)
            Text(amount).dsText(OverviewSpec.legendGridAmount).foregroundStyle(isAnomaly ? DS.Color.warnInk : DS.Color.ink)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .frame(width: OverviewSpec.legendAmountColumn, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var flowRow: some View {
        let ink = isAnomaly ? DS.Color.warnInk : DS.Color.ink
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.s4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: OverviewSpec.legendGap))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: OverviewSpec.legendGap) {
                DSOverviewSwatch(color: color).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] }
                Text(name).dsText(isDrill ? DS.Font.tBody : DS.Font.tLabel)
                    .fontWeight(isAnomaly ? .semibold : .regular).foregroundStyle(ink).lineLimit(stacked ? nil : 1)
                if let share {
                    Text(share).dsText(isDrill ? DS.Font.tSub : DS.Font.tCaption)
                        .monospacedDigit().foregroundStyle(DS.Color.ink3).fixedSize()
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: OverviewSpec.legendGap) {
                Spacer(minLength: .zero)
                if let delta {
                    Text(delta).dsText(DS.Font.tCaption).monospacedDigit()
                        .fontWeight(isAnomaly || !isDrill ? .semibold : .regular)
                        .foregroundStyle(isAnomaly ? DS.Color.warnInk : DS.Color.ink3).fixedSize()
                }
                Text(amount).dsText(OverviewSpec.legendAmount).foregroundStyle(ink)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                    .frame(minWidth: OverviewSpec.legendAmountWidth, alignment: .trailing)
            }
        }
        .padding(.vertical, stacked ? DS.Space.s4 : .zero)
        .accessibilityElement(children: .combine)
    }
    public init(name: String, amount: String, color: Color, share: String?, delta: String?, isAnomaly: Bool, isDrill: Bool = false, grid: Bool = false) {
        self.name = name
        self.amount = amount
        self.color = color
        self.share = share
        self.delta = delta
        self.isAnomaly = isAnomaly
        self.isDrill = isDrill
        self.grid = grid
    }
}

public struct DSOverviewSwatch: View {
    public let color: Color
    public var size = DS.Size.legendSwatch

    public var body: some View {
        Rectangle().fill(color).frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: DS.Radius.xs, style: .continuous))
            .accessibilityHidden(true)
    }
    public init(color: Color, size: CGFloat = DS.Size.legendSwatch) {
        self.color = color
        self.size = size
    }
}
