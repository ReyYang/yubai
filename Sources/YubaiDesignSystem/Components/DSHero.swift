import SwiftUI

public struct DSHero: View {
    public struct Day: Identifiable {
        public enum State { case past, warning, today, future }
        public let id: Int
        public let height: CGFloat
        public let state: State
        public var color: Color {
            switch state {
            case .past: DS.Color.chart4
            case .warning: DS.Color.warn
            case .today: DS.Color.accent
            case .future: DS.Color.track
            }
        }
        public init(id: Int, height: CGFloat, state: State) {
            self.id = id
            self.height = height
            self.state = state
        }
    }
    public let amount: String
    public let daily: String
    public let remainingDays: Int
    public let days: [Day]
    public let budgets: [DSBudget]
    public var onAmount: () -> Void = {}
    public var title = "还能花"
    public var tint = DS.Color.ink
    public var titleTint = DS.Color.ink3
    public var guide: CGFloat? = HomeSpec.barGuide
    public var onBudget: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride

    public var body: some View {
        VStack(spacing: 0) {
            Button(action: onAmount) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.s8))
                    : AnyLayout(HStackLayout(alignment: .bottom, spacing: DS.Space.s8))
                layout {
                    VStack(alignment: .leading, spacing: HomeSpec.heroLabelGap) {
                        HStack(spacing: HomeSpec.heroLabelGap) {
                            Text(title).dsText(DS.Font.tSub)
                            DSIconView(icon: .chevron, size: HomeSpec.chevron, color: titleTint)
                        }.foregroundStyle(titleTint)
                        Text(amount).dsText(DS.Font.nHero).foregroundStyle(tint).lineLimit(1)
                            .minimumScaleFactor(HomeSpec.numberMinimumScale)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                            .animation(DSMotion.animation(.number, reduceMotion: reduceMotion), value: amount)
                            .accessibilityLabel(amount.contains("•") ? "金额已隐藏" : amount)
                            .accessibilityIdentifier("availableFunds")
                    }.dsFillWidth()
                    VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 0) {
                        if !daily.isEmpty {
                            Text("每天 \(daily)").dsText(DS.Font.tLabelStrong).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        }
                        Text("还剩 \(remainingDays) 天").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                            .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                    }.foregroundStyle(DS.Color.ink).dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .fixedSize().padding(.bottom, HomeSpec.heroDailyBottom)
                }.contentShape(Rectangle())
            }.dsPressStyle().accessibilityLabel(title + "，查看算式").accessibilityValue(amount.contains("•") ? "金额已隐藏" : amount)
                .accessibilityIdentifier("fundsFormula")
            DSDayBars(days: days, guide: guide).padding(.top, DS.Space.s8)
            DSHomeBudgetColumns(budgets: budgets, onBudget: onBudget)
        }.dsFillWidth()
    }

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    public init(amount: String, daily: String, remainingDays: Int, days: [Day], budgets: [DSBudget], onAmount: @escaping () -> Void = {}, title: String = "还能花", tint: Color = DS.Color.ink, titleTint: Color = DS.Color.ink3, guide: CGFloat? = HomeSpec.barGuide, onBudget: (() -> Void)? = nil) {
        self.amount = amount
        self.daily = daily
        self.remainingDays = remainingDays
        self.days = days
        self.budgets = budgets
        self.onAmount = onAmount
        self.title = title
        self.tint = tint
        self.titleTint = titleTint
        self.guide = guide
        self.onBudget = onBudget
    }
}
