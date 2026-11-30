import SwiftUI

public struct DSBalanceChart: View {
    public let values: [Int64]
    public let startLabel: String
    public let highlightLabel: String?
    public let highlightIndex: Int?
    public let endLabel: String
    public var hidesAmounts = false

    public var body: some View {
        let _ = OverviewRenderCounts.hit("balanceChartBody")
        let visibleHighlight = hidesAmounts ? nil : highlightLabel
        VStack(spacing: OverviewSpec.headingGap) {
            GeometryReader { geometry in
                let points = plot(in: geometry.size)
                let line = Path { path in path.addLines(points) }
                Path { path in
                    guard let first = points.first, let last = points.last else { return }
                    path.addLines(points)
                    path.addLine(to: CGPoint(x: last.x, y: geometry.size.height))
                    path.addLine(to: CGPoint(x: first.x, y: geometry.size.height))
                    path.closeSubpath()
                }.fill(DS.Color.accent.opacity(OverviewSpec.chartAreaOpacity))
                BalanceChartStroke(line: line)
                if !hidesAmounts, let index = highlightIndex, points.indices.contains(index) {
                    Circle().fill(DS.Color.bg)
                        .overlay(Circle().strokeBorder(DS.Color.accent, lineWidth: DS.Stroke.focus))
                        .frame(width: OverviewSpec.chartHighlightDot, height: OverviewSpec.chartHighlightDot)
                        .position(points[index])
                }
                if let last = points.last {
                    Circle().fill(DS.Color.accent)
                        .overlay(Circle().stroke(DS.Color.bg, lineWidth: OverviewSpec.chartStroke))
                        .frame(width: OverviewSpec.chartEndDot, height: OverviewSpec.chartEndDot)
                        .position(last)
                }
            }.frame(height: OverviewSpec.chartHeight)
            HStack {
                Text(startLabel)
                Spacer(minLength: DS.Space.s4)
                if let visibleHighlight {
                    Text(visibleHighlight).lineLimit(1)
                    Spacer(minLength: DS.Space.s4)
                }
                Text(endLabel)
            }.dsText(OverviewSpec.tiny).foregroundStyle(DS.Color.ink3)
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel("近 30 天余额走势")
            .accessibilityValue([startLabel, visibleHighlight, endLabel].compactMap { $0 }.joined(separator: "，"))
            .accessibilityIdentifier("accountBalanceChart")
    }

    private func plot(in size: CGSize) -> [CGPoint] {
        let values = hidesAmounts ? [Int64(0), 0] : values
        guard let minValue = values.min(), let maxValue = values.max() else { return [] }
        let range = Double(maxValue) - Double(minValue)
        let horizontal = max(0, size.width - 2 * OverviewSpec.chartHorizontalInset)
        let vertical = max(0, size.height - 2 * OverviewSpec.chartVerticalInset)
        return values.enumerated().map { index, value in
            let x = Double(index) / Double(max(1, values.count - 1))
            let y = range > 0 ? (Double(maxValue) - Double(value)) / range : 0.5
            return CGPoint(x: OverviewSpec.chartHorizontalInset + horizontal * x,
                           y: OverviewSpec.chartVerticalInset + vertical * y)
        }
    }
    public init(values: [Int64], startLabel: String, highlightLabel: String?, highlightIndex: Int?, endLabel: String, hidesAmounts: Bool = false) {
        self.values = values
        self.startLabel = startLabel
        self.highlightLabel = highlightLabel
        self.highlightIndex = highlightIndex
        self.endLabel = endLabel
        self.hidesAmounts = hidesAmounts
    }
}

private struct BalanceChartStroke: View {
    let line: Path
    @State private var trimProgress = CGFloat.zero
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled

    var body: some View {
        let _ = OverviewRenderCounts.hit("balanceChartStroke")
        let animate = animationsEnabled && !(reduceMotionOverride ?? systemReduceMotion)
        line.trim(from: .zero, to: animate ? trimProgress : 1)
            .stroke(DS.Color.accent, style: StrokeStyle(lineWidth: OverviewSpec.chartStroke, lineCap: .round, lineJoin: .round))
            .allowsHitTesting(false)
            .onAppear {
                guard trimProgress == 0 else { return }
                withAnimation(animationsEnabled ? DSMotion.animation(.progress, reduceMotion: reduceMotionOverride ?? systemReduceMotion) : nil) { trimProgress = 1 }
            }
    }
}
