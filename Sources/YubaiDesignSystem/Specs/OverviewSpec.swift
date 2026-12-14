import SwiftUI

/// Canvas numbers the shared components draw with. The app adds its page-only
/// numbers in an extension in `Sources/YubaiApp/Features/Overview/OverviewSpec.swift`.
public enum OverviewSpec {
    public static let headingGap: CGFloat = 2 // canvas Review.dc.html: title to number
    public static let alertVertical: CGFloat = 14 // canvas Review.dc.html: anomaly card vertical inset
    static let alertSubtitleGap: CGFloat = 3 // canvas Review.dc.html: anomaly subtitle gap
    static let legendGap: CGFloat = 10 // canvas Review.dc.html: legend and ReviewDrill.dc.html bill columns
    static let legendAmountWidth: CGFloat = 76 // canvas Review.dc.html: legend and drill amount spine
    // design-v2 canvas Main.dc.html 全景图例: grid 10 / 1fr / 56 / 92, column gap 12, row 48, hairline from the name
    static let legendGridGap: CGFloat = 12
    static let legendDeltaColumn: CGFloat = 56
    static let legendAmountColumn: CGFloat = 92
    static let legendRow: CGFloat = 48
    static let legendNameGap: CGFloat = 8
    static let legendGridAmount = DS.TextStyle(size: 18, lineHeight: 22, weight: .semibold, tracking: 0, family: .text, relativeTo: .body, monospacedDigit: true)
    static let donutGap: CGFloat = 1.5 // canvas Review.dc.html: arc gap measured along the center line
    static let donutInset = DS.Size.donutStroke / 2 // canvas Review.dc.html: keep stroke inside DS ring diameter
    static let donutCenterline = DS.Size.donut - DS.Size.donutStroke // canvas Review.dc.html: circumference for arc gaps
    public static let optionHeight: CGFloat = 48 // canvas Review-Period.dc.html: option row
    static let drillBarHeight: CGFloat = 12 // canvas ReviewDrill.dc.html: subcategory split
    public static let barGap: CGFloat = 2 // canvas ReviewDrill.dc.html and Assets.dc.html: stacked segment separation
    static let assetsBarHeight: CGFloat = 14 // canvas Assets.dc.html: liquid cash split
    static let chartHeight: CGFloat = 84 // canvas Account.dc.html: plot height
    static let chartStroke: CGFloat = 2 // canvas Account.dc.html: balance line and endpoint ring
    static let chartAreaOpacity = 0.12 // canvas Account.dc.html: area tint
    static let chartEndDot: CGFloat = 8 // canvas Account.dc.html: endpoint diameter
    static let chartHighlightDot: CGFloat = 6 // canvas Account.dc.html: highlight diameter
    static let chartVerticalInset: CGFloat = 6 // canvas Account.dc.html: plot edge clearance
    static let chartHorizontalInset: CGFloat = 2 // canvas Account.dc.html: x-axis endpoint inset
    // canvas Review.dc.html: legend amount
    static let legendAmount = DS.TextStyle(size: 16, lineHeight: 22, weight: .semibold, tracking: 0, family: .text, relativeTo: .body, monospacedDigit: true)
    // canvas Account.dc.html: axis labels and Review-Period.dc.html: date field caption
    public static let tiny = DS.TextStyle(size: 11, lineHeight: 14, weight: .regular, tracking: 0, family: .text, relativeTo: .caption2, monospacedDigit: true)
}
