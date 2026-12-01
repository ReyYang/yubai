import SwiftUI

public struct AmountLabel: View {
    public enum Role {
        case hero, display, input, large, amount, small, day, chart, summary, card, donut, account
        public var font: YubaiFont.Style {
            switch self {
            case .hero: YubaiFont.amountHero
            case .display: YubaiFont.amountDisplay
            case .input: YubaiFont.amountInput
            case .large: YubaiFont.amountLarge
            case .amount: YubaiFont.amount
            case .small: YubaiFont.amountSmall
            case .day: YubaiFont.amountDay
            case .chart: YubaiFont.chartValue
            case .summary: YubaiFont.amountSummary
            case .card: YubaiFont.amountCard
            case .donut: YubaiFont.amountDonut
            case .account: YubaiFont.amountAccount
            }
        }
    }
    public enum Sign { case automatic, inflow, outflow, none }
    @Environment(\.dynamicTypeSize) private var textSize
    public let cents: Int64
    public var large = false
    public var role: Role? = nil
    public var sign: Sign = .automatic
    public var currency: Bool? = nil
    public var ink: Color = YubaiColor.label
    private var resolvedRole: Role { role ?? (large ? .display : .amount) }
    private var showsCurrency: Bool { currency ?? (resolvedRole == .hero || resolvedRole == .display) }
    private var text: String { Self.text(cents, sign: sign, currency: showsCurrency) }
    private var numericValue: Double {
        switch sign { case .automatic: Double(cents) / 100; case .inflow, .none: abs(Double(cents)) / 100; case .outflow: -abs(Double(cents)) / 100 }
    }
    public var body: some View {
        let font = resolvedRole.font
        Text(text).numberTransition(value: numericValue)
            .yubaiFont(font).foregroundStyle(ink)
            // Page headline numerals are the one scale-to-fit exception.
            // Keep the full amount together, including the last cent digit.
            .lineLimit(resolvedRole == .hero || resolvedRole == .display ? 1 : nil)
            .minimumScaleFactor(resolvedRole == .hero || resolvedRole == .display ? 0.1 : 1)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(text)
    }
    public static func text(_ cents: Int64, sign: Sign = .automatic, currency: Bool = false) -> String {
        let magnitude = cents.magnitude
        let units = magnitude / 100
        let digits = String(units)
        let grouped = digits.enumerated().map { index, digit in (index > 0 && (digits.count - index) % 3 == 0 ? "," : "") + String(digit) }.joined()
        let prefix: String
        switch sign { case .automatic: prefix = cents < 0 ? "−" : ""; case .inflow: prefix = "+"; case .outflow: prefix = "−"; case .none: prefix = "" }
        let fraction = magnitude % 100
        let currencyText = currency ? "¥" : ""
        let fractionText = fraction < 10 ? "0" + String(fraction) : String(fraction)
        return prefix + currencyText + grouped + "." + fractionText
    }
    public init(cents: Int64, large: Bool = false, role: Role? = nil, sign: Sign = .automatic, currency: Bool? = nil, ink: Color = YubaiColor.label) {
        self.cents = cents
        self.large = large
        self.role = role
        self.sign = sign
        self.currency = currency
        self.ink = ink
    }
}
