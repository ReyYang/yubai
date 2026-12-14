import OSLog
import YubaiDesignSystem
import SwiftUI

extension OverviewSpec {
    static let periodTop: CGFloat = 10 // canvas Review.dc.html: period pill below segmented control
    static let inlineGap: CGFloat = 6 // canvas Review.dc.html: period pill and Assets.dc.html cash labels
    static let pillTrailing: CGFloat = 10 // canvas Review.dc.html: period pill trailing inset
    static let totalsTop: CGFloat = 18 // canvas Review.dc.html: totals above anomaly card
    static let sectionTop: CGFloat = 22 // canvas Review.dc.html: donut section and ReviewDrill.dc.html small categories
    static let organizeHeight: CGFloat = 36 // Extra.dc.html 全景 · 兜底类最大: 去整理 pill
    static let sheetHeader: CGFloat = 48 // canvas Review-Period.dc.html: sheet heading
    static let dateBoxHeight: CGFloat = 52 // canvas Review-Period.dc.html: date boxes
    static let periodBottom: CGFloat = 34 // canvas Review-Period.dc.html: primary button bottom clearance
    static let drillTop: CGFloat = 10 // canvas ReviewDrill.dc.html: detail hero inset
    static let drillRowHeight: CGFloat = 48 // canvas ReviewDrill.dc.html: subcategory rows and budget link
    static let drillBillsTop: CGFloat = 18 // canvas ReviewDrill.dc.html: bills section
    static let budgetInset: CGFloat = 14 // canvas ReviewDrill.dc.html: budget link horizontal inset
    static let accountRowHeight: CGFloat = 56 // canvas Assets.dc.html: account rows
    static let investRowHeight: CGFloat = 52 // canvas Assets.dc.html: investment rows
    static let investButtonInset: CGFloat = 14 // canvas Assets.dc.html: secondary capsule padding
    static let accountActionHeight: CGFloat = 48 // canvas Account.dc.html: reconcile and transfer controls
    static let accountPrimaryShare: CGFloat = 2.0 / 3.0 // canvas Account.dc.html: 2:1 action grid
    static let accountNavWing: CGFloat = 72 // canvas Account.dc.html: equal navigation side columns
    static let valuationBoxHeight: CGFloat = 64 // canvas Account-Reconcile.dc.html: pair of balance boxes
    static let valuationBoxVertical: CGFloat = 10 // canvas Account-Reconcile.dc.html: balance box inset
    static let valuationApplyTop: CGFloat = 14 // canvas Account-Reconcile.dc.html: gap before apply
    static let valuationTrayHeight: CGFloat = 280 // canvas Account-Reconcile.dc.html: keypad tray including bottom safe area
    static let recoveryOverdueDays = 30 // canvas Q-Spec 算法 3: 超过 30 天的日期用 warn-ink
    static let recoveryRowHeight: CGFloat = 60 // canvas Q-Recover: 列表行最小高 60
    static let recoveryPersonHeight: CGFloat = 56 // canvas Q-Recover: AA 每人一行 56
    static let recoveryReceive: CGFloat = 36 // canvas Q-Recover: 「收到了」按钮高 36
    static let recoveryListTop: CGFloat = 24 // canvas Q-Recover: 总数到列表 24
    static let recoveryAmountBox: CGFloat = 64 // canvas YHU-18 K08: 行内展开里的金额框高 64
    static let recoveriesEmptyTop: CGFloat = 120 // canvas Q-Recover: 「都收回了」离总数 120
    static let disabledOpacity = 0.4 // canvas Account-Reconcile.dc.html: zero difference apply state

    // canvas yhu-7/yhu7-Specs.dc.html: 流动现金归属分组卡子行左竖线
    static let ownershipBarWidth: CGFloat = 2
    static let ownershipBarInset: CGFloat = 10

    // canvas Review.dc.html: 攒下 amount
    static let saved = DS.TextStyle(size: 22, lineHeight: 28, weight: .semibold, tracking: 0, family: .text, relativeTo: .title2, monospacedDigit: true)
    // canvas Account-Reconcile.dc.html: difference
    static let difference = DS.TextStyle(size: 28, lineHeight: 34, weight: .bold, tracking: -0.5, family: .text, relativeTo: .title, monospacedDigit: true)
}

