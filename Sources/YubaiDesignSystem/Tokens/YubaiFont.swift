import SwiftUI

public enum YubaiFont {
    /// Floating navigation stays compact; the system viewer supplies large labels.
    static let floatingChromeCeiling = DynamicTypeSize.large
    public enum Family: Equatable { case num, sans, code }
    public struct Style {
        public let size: CGFloat
        public let lineHeight: CGFloat
        public let weight: Font.Weight
        public let family: Family
        public var tracking: CGFloat = 0
        public var relativeTo: Font.TextStyle = .body
        public var design: Font.Design { switch family { case .num: .rounded; case .sans: .default; case .code: .monospaced } }
    }
    public static let entryAmount = Style(size: 48, lineHeight: 56, weight: .semibold, family: .num, tracking: -1.5, relativeTo: .largeTitle)
    static let entrySheetTitle = Style(size: 17, lineHeight: 24, weight: .semibold, family: .sans, relativeTo: .headline)
    static let destructiveAction = Style(size: 16, lineHeight: 22, weight: .medium, family: .sans, relativeTo: .headline)
    static let amountHero = Style(size: 48, lineHeight: 54, weight: .semibold, family: .num, tracking: -2, relativeTo: .largeTitle)
    public static let amountDisplay = Style(size: 44, lineHeight: 50, weight: .semibold, family: .num, tracking: -1.5, relativeTo: .largeTitle)
    static let amountInput = Style(size: 38, lineHeight: 46, weight: .semibold, family: .num, tracking: -1, relativeTo: .title)
    public static let amountLarge = Style(size: 30, lineHeight: 36, weight: .semibold, family: .num, tracking: -0.5, relativeTo: .title)
    public static let amount = Style(size: 15, lineHeight: 20, weight: .semibold, family: .num, tracking: 0, relativeTo: .body)
    public static let amountSmall = Style(size: 13, lineHeight: 18, weight: .medium, family: .num, tracking: 0, relativeTo: .footnote)
    static let amountCaption = Style(size: 12, lineHeight: 18, weight: .medium, family: .num, relativeTo: .caption)
    static let amountDay = Style(size: 18, lineHeight: 24, weight: .semibold, family: .num, tracking: -0.3, relativeTo: .headline)
    // Numeric sizes specified by the approved V3 summary tiles and donut.
    public static let amountSummary = Style(size: 17, lineHeight: 24, weight: .semibold, family: .num, relativeTo: .headline)
    public static let amountCard = Style(size: 20, lineHeight: 28, weight: .semibold, family: .num, relativeTo: .title3)
    public static let amountDonut = Style(size: 22, lineHeight: 28, weight: .semibold, family: .num, relativeTo: .title2)
    public static let amountAccount = Style(size: 24, lineHeight: 30, weight: .semibold, family: .num, relativeTo: .title2)
    public static let chartValue = Style(size: 11, lineHeight: 14, weight: .medium, family: .num, tracking: 0, relativeTo: .caption2)
    public static let lead = Style(size: 22, lineHeight: 32, weight: .semibold, family: .sans, tracking: 0, relativeTo: .title2)
    static let quote = Style(size: 20, lineHeight: 30, weight: .semibold, family: .sans, tracking: 0, relativeTo: .title3)
    public static let heroLabel = Style(size: 17, lineHeight: 24, weight: .semibold, family: .sans, tracking: 0, relativeTo: .headline)
    public static let cardTitle = Style(size: 16, lineHeight: 22, weight: .semibold, family: .sans, tracking: 0, relativeTo: .headline)
    public static let month = Style(size: 17, lineHeight: 24, weight: .semibold, family: .sans, tracking: 0, relativeTo: .headline)
    public static let navTitle = Style(size: 16, lineHeight: 22, weight: .bold, family: .sans, tracking: 0, relativeTo: .headline)
    public static let body = Style(size: 15, lineHeight: 22, weight: .regular, family: .sans, tracking: 0, relativeTo: .body)
    public static let rowTitle = Style(size: 15, lineHeight: 20, weight: .medium, family: .sans, tracking: 0, relativeTo: .body)
    static let fieldValue = Style(size: 16, lineHeight: 24, weight: .regular, family: .sans, relativeTo: .body)
    public static let row = Style(size: 14, lineHeight: 20, weight: .regular, family: .sans, tracking: 0, relativeTo: .body)
    public static let callout = Style(size: 13, lineHeight: 20, weight: .regular, family: .sans, tracking: 0, relativeTo: .callout)
    public static let caption = Style(size: 12, lineHeight: 18, weight: .regular, family: .sans, tracking: 0, relativeTo: .caption)
    public static let code = Style(size: 12, lineHeight: 18, weight: .regular, family: .code, relativeTo: .caption)
    static let receiptTime = Style(size: 11, lineHeight: 16, weight: .regular, family: .code, relativeTo: .caption2)
    public static let receiptAmount = Style(size: 14, lineHeight: 20, weight: .medium, family: .code, relativeTo: .body)
    static let receiptTotal = Style(size: 22, lineHeight: 28, weight: .semibold, family: .code, relativeTo: .title2)
    public static let meta = Style(size: 11, lineHeight: 16, weight: .regular, family: .sans, tracking: 0, relativeTo: .caption2)
    static let chartLabel = Style(size: 10, lineHeight: 12, weight: .regular, family: .sans, tracking: 0, relativeTo: .caption2)
    static let tabLabel = Style(size: 10, lineHeight: 12, weight: .medium, family: .sans, tracking: 0, relativeTo: .caption2)
    public static let tabIcon = Style(size: 20, lineHeight: 24, weight: .regular, family: .sans, relativeTo: .title3)
    public static let addIcon = Style(size: 24, lineHeight: 28, weight: .semibold, family: .sans, relativeTo: .title2)
    public static let button = Style(size: 15, lineHeight: 20, weight: .medium, family: .sans, tracking: 0, relativeTo: .headline)
    static let keypadAction = Style(size: 17, lineHeight: 22, weight: .semibold, family: .sans, relativeTo: .headline)
}

extension YubaiFont {
    static let savingsHero = Style(size: 40, lineHeight: 48, weight: .semibold, family: .num, tracking: -1.5, relativeTo: .largeTitle)
    static let partBalance = Style(size: YubaiFont.row.size, lineHeight: 20, weight: .semibold, family: .num, relativeTo: .footnote)
    static let butlerTitle = Style(size: YubaiFont.entrySheetTitle.size, lineHeight: 24, weight: .semibold, family: .sans, relativeTo: .headline)
    static let waterToday = Style(size: 10, lineHeight: 14, weight: .regular, family: .sans, relativeTo: .caption2)
}
