import SwiftUI

/// Canvas numbers the shared components draw with. The app adds its page-only
/// numbers in an extension in `Sources/YubaiApp/Features/Home/HomeSpec.swift`.
public enum HomeSpec {
    public static let heroLabelGap: CGFloat = 2 // canvas Home.dc.html: 还能花 label
    static let heroDailyBottom: CGFloat = 5 // canvas Home.dc.html: daily allowance
    public static let chevron: CGFloat = 14 // canvas Home.dc.html: hero chevron
    public static let navIcon: CGFloat = 22 // canvas Home.dc.html: settings and tab icons
    public static let barRadius: CGFloat = 2 // canvas Home.dc.html: daily bar corners
    public static let barGuide: CGFloat = 13 // canvas Home.dc.html: even pace line
    public static let gap6: CGFloat = 6 // canvas Home.dc.html: inline tag and tab spacing
    public static let tabWidth: CGFloat = 64 // canvas Review.dc.html: centered side tabs
    static let tabIconGap: CGFloat = 2 // canvas Review.dc.html: tab icon and label gap
    static let entryWidth: CGFloat = 124 // canvas Home.dc.html: central CTA
    public static let tabHeight: CGFloat = 62 // canvas Home.dc.html: bottom bar
    public static let segmentedWidth: CGFloat = 200 // canvas Review.dc.html: overview segmented control
    public static let numberMinimumScale: CGFloat = 0.65 // canvas Home.dc.html: worst-case numbers stay visible
    public static let heroMaxScale: CGFloat = 1.35 // canvas Spend-Spec.dc.html: 大数字最多放大 1.35 倍
    public static let heroMinimumScale: CGFloat = 0.8 // canvas Spend-Spec.dc.html: 大数字最小缩到 0.8
    public static let formulaTop: CGFloat = 14 // canvas Budget.dc.html: formula card
    public static let budgetRow: CGFloat = 62 // canvas Budget.dc.html: calm and draggable rows
    static let billCenterInset: CGFloat = 24 // canvas Bill.dc.html: name and effect inset
    static let billCardTop: CGFloat = 6 // canvas Bill.dc.html: floating card upper inset
    static let recoveryTop: CGFloat = 22 // canvas Bill.dc.html: recovery card gap
    public static let effectHeight: CGFloat = 34 // canvas Bill.dc.html: effect pill
    static let menuTop: CGFloat = 48 // canvas Bill.dc.html: menu offset
    static let routeIcon: CGFloat = 15 // canvas Bill.dc.html: route pill icon
    // canvas Home.dc.html: overspend prefix
    static let tinyStrong = DS.TextStyle(size: 11, lineHeight: 15, weight: .semibold, tracking: 0, family: .text, relativeTo: .caption2, monospacedDigit: false)
    // canvas Home.dc.html: budget amount
    public static let headerNumber = DS.TextStyle(size: 15, lineHeight: 20, weight: .medium, tracking: 0, family: .num, relativeTo: .body, monospacedDigit: true)
    // canvas Home.dc.html: search handoff text
    public static let medium = DS.TextStyle(size: 15, lineHeight: 20, weight: .medium, tracking: 0, family: .text, relativeTo: .body, monospacedDigit: false)
    // canvas Bill.dc.html: name
    public static let billName = DS.TextStyle(size: 16, lineHeight: 22, weight: .regular, tracking: 0, family: .text, relativeTo: .body, monospacedDigit: false)
    // canvas Bill.dc.html: route pills and receipt action
    public static let routeName = DS.TextStyle(size: 14, lineHeight: 20, weight: .semibold, tracking: 0, family: .text, relativeTo: .subheadline, monospacedDigit: false)
}
