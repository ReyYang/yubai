import SwiftUI

/// Canvas numbers the shared components draw with. The app adds its page-only
/// numbers in an extension in `Sources/YubaiApp/Features/Entry/EntrySpec.swift`.
public enum EntrySpec {
    public static let midpoint: CGFloat = 0.5 // SPEC §§2, 6, center tab and pill rows
    public static let gap: CGFloat = 6 // SPEC §§3–4
    public static let compactPadding: CGFloat = 10 // SPEC §§3, 5, 7
    public static let categoryIcon: CGFloat = 22 // SPEC §4
    public static let guessInset: CGFloat = 3 // SPEC §4
    public static let guessRing: CGFloat = 2 // SPEC §4
    static let routeIcon: CGFloat = 18 // SPEC §5
    public static let trailingPadding: CGFloat = 14 // SPEC §§5–6, 8
    public static let calendarWidth: CGFloat = 300 // canvas Entry.dc.html: calendar card width
    static let calendarHeader: CGFloat = 32 // canvas Entry.dc.html: calendar header
    static let calendarDay: CGFloat = 36 // canvas Entry.dc.html: calendar grid row
    public static let calendarGap: CGFloat = 10 // canvas Entry.dc.html: spacing above time pill and below divider
    public static let grabberWidth: CGFloat = 36 // SPEC §2
    public static let grabberHeight: CGFloat = 5 // SPEC §2
    public static let dragMinimum: CGFloat = 6 // design-v2 Spec-Gestures: 竖向位移 > 6 才接管
    public static let dismissVelocity: CGFloat = 600 // design-v2 Spec-Gestures: 下行速度 > 600 → 收起
    public static let openingTapBlock: TimeInterval = 0.6 // 产品审计 42：弹出途中防误触遮罩关闭
    public static let dismissDistance: CGFloat = 140 // design-v2 Spec-Gestures: 位移 > 140 → 收起
    public static let rubberLimit: CGFloat = 40 // design-v2 Spec-Gestures: 向上橡皮筋 40 × (1 − 1/(1 + d/120))
    public static let rubberScale: CGFloat = 120 // design-v2 Spec-Gestures: 向上橡皮筋
    public static let scrimFadeDistance: CGFloat = 520 // design-v2 Spec-Gestures: 遮罩透明度 = 1 − y / 520
    public static let reduceMotionDuration = 0.15 // SPEC §11
    public static let springEpsilon = 0.25 // SPEC §11, stop sampling below a point fraction
    public static let dismissOvershoot: CGFloat = 28 // SPEC §11, carry the moving edge offscreen
    public static let saveCloseDuration = 0.4 // SPEC §11, next entry is available within 400 ms
    public static let fadeSpeed = DSMotion.smooth.settlingDuration(fromValue: 0.0, toValue: 1.0, initialVelocity: 0.0, epsilon: 0.001) / reduceMotionDuration // SPEC §11, opacity-only transition
}
