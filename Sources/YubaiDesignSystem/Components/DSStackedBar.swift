import SwiftUI

public struct DSStackedBar: View {
    public struct Segment: Identifiable {
        public let id: String
        public let value: Double
        public let color: Color
        public init(id: String, value: Double, color: Color) {
            self.id = id
            self.value = value
            self.color = color
        }
    }

    public enum Kind { case drill, assets }
    public let segments: [Segment]
    public var kind: Kind = .drill
    public var hidesAmounts = false

    public var body: some View {
        let positive = hidesAmounts ? segments.map { Segment(id: $0.id, value: 1, color: DS.Color.ink3) }
            : segments.filter { $0.value > 0 }
        let total = positive.reduce(0) { $0 + $1.value }
        GeometryReader { geometry in
            let width = max(0, geometry.size.width - CGFloat(max(0, positive.count - 1)) * OverviewSpec.barGap)
            HStack(spacing: OverviewSpec.barGap) {
                ForEach(positive) { segment in
                    Rectangle().fill(segment.color).frame(width: width * CGFloat(segment.value / total))
                }
            }.background(positive.isEmpty ? DS.Color.track : DS.Color.bg)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.background(DS.Color.track)
            .frame(height: kind == .drill ? OverviewSpec.drillBarHeight : OverviewSpec.assetsBarHeight)
            .clipShape(kind == .drill ? AnyShape(DS.Shape.pill) : AnyShape(RoundedRectangle(cornerRadius: DS.Radius.xs, style: .continuous)))
            .accessibilityHidden(true)
    }
    public init(segments: [Segment], kind: Kind = .drill, hidesAmounts: Bool = false) {
        self.segments = segments
        self.kind = kind
        self.hidesAmounts = hidesAmounts
    }
}
