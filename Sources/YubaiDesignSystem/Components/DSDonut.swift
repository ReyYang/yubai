import SwiftUI

public enum DSChartPalette {
    public static func colors(anomalies: [Bool]) -> [Color] {
        let palette = [DS.Color.chart1, DS.Color.chart2, DS.Color.chart3, DS.Color.chart4, DS.Color.chart5]
        var index = 0
        return anomalies.map { anomaly in
            if anomaly { return DS.Color.warn }
            defer { index += 1 }
            return palette.indices.contains(index) ? palette[index] : DS.Color.track
        }
    }
}

public struct DSDonut: View {
    public struct Slice: Identifiable {
        public let id: String
        public let name: String
        public let value: Double
        public let amount: String
        public var isAnomaly = false
        public var delta: String? = nil
        public init(id: String, name: String, value: Double, amount: String, isAnomaly: Bool = false, delta: String? = nil) {
            self.id = id
            self.name = name
            self.value = value
            self.amount = amount
            self.isAnomaly = isAnomaly
            self.delta = delta
        }
    }
    public let slices: [Slice]
    public var identifierPrefix = "overviewCategory_"
    public var showsShares = true
    public var hidesAmounts = false
    public var onSelect: (String) -> Void = { _ in }

    public var body: some View {
        let sorted = slices.filter { $0.value > 0 }.sorted {
            hidesAmounts || $0.value == $1.value ? $0.id < $1.id : $0.value > $1.value
        }
        let total = sorted.reduce(0) { $0 + $1.value }
        let colors = hidesAmounts ? Array(repeating: DS.Color.ink3, count: sorted.count)
            : DSChartPalette.colors(anomalies: sorted.map(\.isAnomaly))
        let ends = sorted.reduce(into: [0.0]) { boundaries, slice in
            let share = hidesAmounts ? 1 / Double(sorted.count) : slice.value / total
            boundaries.append((boundaries.last ?? 0) + share)
        }
        let gap = Double(OverviewSpec.donutGap / OverviewSpec.donutCenterline) / .pi

        VStack(spacing: DS.Space.s8) {
            ZStack {
                Circle().stroke(DS.Color.track, lineWidth: DS.Size.donutStroke)
                ForEach(Array(sorted.enumerated()), id: \.element.id) { index, slice in
                    let start = ends[index]
                    let end = ends[index + 1]
                    let inset = sorted.count == 1 ? 0 : min(gap, (end - start) / 2)
                    Circle().trim(from: start, to: end - inset)
                        .stroke(colors[index], lineWidth: DS.Size.donutStroke)
                        .rotationEffect(.radians(-.pi / 2))
                }
                if !hidesAmounts, let largest = sorted.first {
                    VStack(spacing: .zero) {
                        Text("最多").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                        Text(largest.name).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                            .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                    }.padding(DS.Space.s12)
                }
            }.padding(OverviewSpec.donutInset)
                .frame(width: DS.Size.donut, height: DS.Size.donut)
                .accessibilityHidden(true)
            VStack(spacing: .zero) {
                ForEach(Array(sorted.enumerated()), id: \.element.id) { index, slice in
                    Button { onSelect(slice.id) } label: {
                        DSOverviewLegendRow(name: slice.name, amount: slice.amount, color: colors[index],
                                            share: showsShares && !hidesAmounts ? (slice.value / total).formatted(.percent.precision(.fractionLength(0))) : nil,
                                            delta: hidesAmounts ? nil : slice.delta, isAnomaly: !hidesAmounts && slice.isAnomaly, grid: true)
                        .frame(minHeight: OverviewSpec.legendRow)
                        .overlay(alignment: .bottom) {
                            if index < sorted.count - 1 {
                                DS.Color.separator.frame(height: DS.Stroke.hairline)
                                    .padding(.leading, DS.Size.legendSwatch + OverviewSpec.legendGridGap)
                            }
                        }
                        .contentShape(Rectangle())
                    }.dsPressStyle().accessibilityIdentifier(identifierPrefix + slice.id)
                }
            }.dsFillWidth()
        }.frame(maxWidth: .infinity)
    }
    public init(slices: [Slice], identifierPrefix: String = "overviewCategory_", showsShares: Bool = true, hidesAmounts: Bool = false, onSelect: @escaping (String) -> Void = { _ in }) {
        self.slices = slices
        self.identifierPrefix = identifierPrefix
        self.showsShares = showsShares
        self.hidesAmounts = hidesAmounts
        self.onSelect = onSelect
    }
}
