import SwiftUI

public enum YubaiSpace {
    public static let calendarGap: CGFloat = 1
    public static let none: CGFloat = 0
    public static let space2: CGFloat = 2
    public static let space4: CGFloat = 4
    public static let space6: CGFloat = 6 // 已停用，仅兼容
    public static let space8: CGFloat = 8
    static let space10: CGFloat = 10 // 已停用，仅兼容
    public static let space12: CGFloat = 12
    public static let space16: CGFloat = 16
    static let space18: CGFloat = 18 // 已停用，仅兼容
    public static let space20: CGFloat = 20
    public static let space24: CGFloat = 24
    static let space22: CGFloat = 22
    static let space28: CGFloat = 28

    public static let insetPage = space20
    public static let insetCard = space16
    public static let gapSection = space24
    public static let gapGroup = space12
    public static let gapHeading = space8
    public static let gapAction = space12
    /// Clear space above a sheet's manual header so it sits below the system grabber.
    public static let sheetHeaderTop: CGFloat = 20
    /// Compact clear space at the top of short sheets.
    static let sheetTopCompact: CGFloat = 12
    /// Bottom scroll clearance of a Page, so its last row never rests on the viewport edge.
    public static let pageBottomSafe: CGFloat = 52
    static let emptyTop: CGFloat = 100
    static let messageIndent = space20 * 2
    // H1 已完成；滑动操作保留原有内缩与标签几何，不参与 4/8 网格归一。
    static let swipeActionInset: CGFloat = 6
    static let swipeLabelTrailing: CGFloat = 18
}
