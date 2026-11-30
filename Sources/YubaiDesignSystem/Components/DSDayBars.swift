import SwiftUI

public struct DSDayBars: View {
    public let days: [DSHero.Day]
    public var guide: CGFloat? = HomeSpec.barGuide
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var enabled
    @State private var appeared = false

    public var body: some View {
        let reduceMotion = reduceMotionOverride ?? systemReduceMotion
        HStack(alignment: .bottom, spacing: DS.Size.dayBarGap) {
            ForEach(days) { day in
                RoundedRectangle(cornerRadius: HomeSpec.barRadius, style: .continuous)
                    .fill(day.color).frame(height: day.height)
                    .animation(enabled ? DSMotion.animation(.barGrow, reduceMotion: reduceMotion) : nil, value: day.height)
                    .opacity(reduceMotion && enabled && !appeared ? 0 : 1)
                    .animation(enabled ? DSMotion.animation(.barGrow, reduceMotion: reduceMotion, property: .opacity) : nil, value: appeared)
                    .scaleEffect(x: 1, y: reduceMotion || !enabled || appeared ? 1 : 0, anchor: .bottom)
                    .animation(enabled ? DSMotion.animation(.barGrow, reduceMotion: reduceMotion)?.delay(Double(day.id) * DSMotion.Role.barGrow.staggerDelay) : nil, value: appeared)
            }
        }.frame(height: DS.Size.dayBarsH, alignment: .bottom)
            .overlay(alignment: .bottom) {
                if let guide {
                    Canvas { context, size in
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: size.height - guide))
                        line.addLine(to: CGPoint(x: size.width, y: size.height - guide))
                        context.stroke(line, with: .color(DS.Color.ink3), style: StrokeStyle(lineWidth: DS.Stroke.hairline, dash: [DS.Space.s4]))
                    }.allowsHitTesting(false)
                }
            }.accessibilityHidden(true)
            .onAppear { appeared = true }
    }
    public init(days: [DSHero.Day], guide: CGFloat? = HomeSpec.barGuide) {
        self.days = days
        self.guide = guide
    }
}
