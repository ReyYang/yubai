import SwiftUI

/// Canvas numbers the shared components draw with. The app adds its page-only
/// numbers in an extension in `Sources/YubaiApp/EntrySpec.swift`.
public enum EntrySpec {
    public static let midpoint: CGFloat = 0.5 // SPEC §§2, 6, center tab and pill rows
    public static let gap: CGFloat = 6 // SPEC §§3–4
    public static let compactPadding: CGFloat = 10 // SPEC §§3, 5, 7
    public static let categoryIcon: CGFloat = 22 // SPEC §4
    public static let guessInset: CGFloat = 3 // SPEC §4
    public static let guessRing: CGFloat = 2 // SPEC §4
    static let routeIcon: CGFloat = 18 // SPEC §5
    public static let trailingPadding: CGFloat = 14 // SPEC §§5–6, 8
    static let pillLeading: CGFloat = 11 // SPEC §6
    static let iconOnlyPadding: CGFloat = 9 // SPEC §6
    public static let calendarWidth: CGFloat = 300 // canvas Entry.dc.html: calendar card width
    static let calendarHeader: CGFloat = 32 // canvas Entry.dc.html: calendar header
    static let calendarDay: CGFloat = 36 // canvas Entry.dc.html: calendar grid row
    public static let calendarGap: CGFloat = 10 // canvas Entry.dc.html: spacing above time pill and below divider
}
