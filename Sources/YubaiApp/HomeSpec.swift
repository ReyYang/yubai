import OSLog
import YubaiDesignSystem
import SwiftUI

extension HomeSpec {
    // design-v2 canvas Main.dc.html 撤销提示条 / 长按菜单, Spec-Gestures, Spec-Motion
    static let undoBarSeconds: TimeInterval = 4 // Spec-Gestures 删除后 4 秒撤销条
    static let holdRelease: TimeInterval = 0.3 // after a held press ends, how long its release may still arrive as a tap
    static let menuCardHeight: CGFloat = 64 // Main.dc.html 长按菜单 lifted row
    static let menuGap: CGFloat = 10 // Main.dc.html 长按菜单 row-to-menu gap
    static let menuLift: CGFloat = 1.02 // Spec-Gestures 长按 行放大到 1.02
    static let menuScale: CGFloat = 0.94 // Spec-Motion 长按菜单 scale 0.94 → 1
    static let longPress = 0.45 // Spec-Gestures 按住 0.45 秒

    // design-v2 canvas Q-Select / Q-Select-Cat / Q-Day / Q-Recover（钱迹补功能，2026-11-30）
    static let selectionColumn: CGFloat = 36 // Q-Spec 标注: 勾框列宽 36，行内容右移 36
    static let selectionCheck: CGFloat = 24 // Q-Spec 标注: 勾框 24
    static let selectionTick: CGFloat = 14 // Q-Select: 勾框里的白勾 14
    static let selectionCheckScale: CGFloat = 0.92 // Q-Spec 动效: 勾选 0.92 → 1
    static let selectionNavWing: CGFloat = 88 // Q-Select: 顶栏两侧列 88
    static let selectionBarHeight: CGFloat = 92 // Q-Spec 标注: 底栏 92 高（含 Home 条）
    static let selectionBarTop: CGFloat = 10 // Q-Select: 底栏按钮上边距 10
    static let selectionActionIcon: CGFloat = 18 // Q-Select: 底栏按钮图标 18
    static let selectionCategoryIcon: CGFloat = 22 // Q-Select-Cat: 分类圆里的图标 22
    static let selectionDragStart: CGFloat = 10 // Q-Spec 手势: 沿勾框列拖动，起手 10pt 竖向位移
    static let selectionEdge: CGFloat = 56 // Q-Spec 手势: 到上下边缘自动滚，边缘带 56（行高 60 减去分隔）
    static let dayHeaderHitBottom: CGFloat = 4 // Q-Day: 第一个日期头 32 高，上借问余白条下边距 8、下补 4，点击区到 44
    static let selectionScrollStep: TimeInterval = 0.12 // Q-Spec 手势: 自动滚一行的间隔
    static let swipeIcon: CGFloat = 20 // Main.dc.html 左滑删除 icon

    static let barFloor: CGFloat = 3 // canvas Home.dc.html: absent and zero days
    static let fixtureBarMaximum: Int64 = 130_000 // canvas Home.dc.html: daily scale
    static let fixtureBarWarning: Int64 = 90_000 // canvas Home.dc.html: daily warn
    static let statusHeight: CGFloat = 40 // canvas Home.dc.html: status pill
    static let statusButton: CGFloat = 30 // canvas Home.dc.html: status action
    static let askInset: CGFloat = 14 // canvas Home.dc.html: ask bar leading
    static let tile32: CGFloat = 32 // canvas Home.dc.html: search handoff
    static let statusBottom: CGFloat = 112 // canvas Home.dc.html: running capsule
    static let statusDots: CGFloat = 5 // canvas Home.dc.html: running dots diameter
    static let statusDotOpacities = [1.0, 0.6, 0.3] // canvas Home.dc.html: running dots
    static let statusDotGap: CGFloat = 3 // canvas Home.dc.html: running dots gap
    static let pillBadgeHeight: CGFloat = 22 // canvas Home.dc.html: DeepSeek badge
    static let oftenWidth: CGFloat = 240 // canvas Home.dc.html: 常用 menu width
    static let oftenBottom: CGFloat = 106 // canvas Home.dc.html: 常用 menu bottom edge above the screen bottom
    static let oftenRow: CGFloat = 48 // canvas Home.dc.html: 常用 menu rows
    static let oftenBand: CGFloat = 6 // canvas Home.dc.html: band above 编辑常用
    static let oftenRows = 4 // canvas Home.dc.html: up to four 常用 rows
    static let searchBorder: CGFloat = 1.5 // canvas Home.dc.html: focused search field

    static let formulaSign: CGFloat = 16 // canvas Spend-Formula.dc.html: formula signs
    static let formulaAmount: CGFloat = 112 // canvas Spend-Formula.dc.html: formula number column
    static let formulaRow: CGFloat = 48 // canvas Spend-Formula.dc.html: formula rows
    static let formulaCardVertical: CGFloat = 6 // canvas Spend-Formula.dc.html: formula card top and bottom
    static let factRow: CGFloat = 52 // canvas Spend-Formula.dc.html 这个周期 rows, Spend-Savings.dc.html 记录 rows
    static let budgetTileGap: CGFloat = 10 // canvas Budget.dc.html: amber cards
    static let calmTop: CGFloat = 18 // canvas Budget.dc.html: calm rows
    static let amountPill: CGFloat = 40 // canvas Budget.dc.html: budget edit pill height
    static let amountPillWidth: CGFloat = 112 // canvas Budget.dc.html: budget edit pill width
    static let budgetDeleteDot: CGFloat = 26 // canvas yhu-8-design.html: inline delete circle in budget editor
    static let budgetDeleteIcon: CGFloat = 14 // canvas yhu-8-design.html: minus glyph inside inline delete circle
    static let budgetDragIcon: CGFloat = 18 // canvas yhu-8-design.html: trailing drag handle icon
    static let budgetDragThreshold: CGFloat = 4 // canvas yhu-8-design.html: vertical drag takeover threshold
    static let frequentDragIcon: CGFloat = 16 // canvas yhu-8-design.html: frequent row trailing drag handle
    static let frequentLabelWidth: CGFloat = 54 // canvas yhu-8-design.html: frequent drawer field label column
    static let sheetGrabberWidth: CGFloat = 36 // canvas Budget.dc.html: budget amount sheet grabber, Stage A shape
    static let dismissalDistance: CGFloat = 110 // canvas Bill.dc.html: floating card drag dismissal

    static let personHeight: CGFloat = 56 // canvas Bill.dc.html: AA receipt row
    static let galleryWidth: CGFloat = 440 // canvas Home.dc.html: standalone DS capture width
    static let galleryContentWidth: CGFloat = 350 // canvas Home.dc.html: isolated example content

    // canvas Home.dc.html: status action and short tags
    static let smallStrong = DS.TextStyle(size: 13, lineHeight: 18, weight: .semibold, tracking: 0, family: .text, relativeTo: .footnote, monospacedDigit: false)
    // canvas Home.dc.html: DeepSeek badge
    static let pillBadge = DS.TextStyle(size: 11, lineHeight: 18, weight: .regular, tracking: 0, family: .text, relativeTo: .caption2, monospacedDigit: false)
    // canvas Spend-Formula.dc.html 这个周期 and Spend-Savings.dc.html 记录: 16 semibold amounts
    static let factAmount = DS.TextStyle(size: 16, lineHeight: 22, weight: .semibold, tracking: 0, family: .num, relativeTo: .body, monospacedDigit: true)
    // canvas Home.dc.html: 常用 menu amounts
    static let oftenAmount = DS.TextStyle(size: 16, lineHeight: 22, weight: .regular, tracking: 0, family: .num, relativeTo: .body, monospacedDigit: true)
    // canvas Bill.dc.html: outstanding amount
    static let receiptAmount = DS.TextStyle(size: 22, lineHeight: 26, weight: .semibold, tracking: 0, family: .num, relativeTo: .title2, monospacedDigit: true)
    // canvas Bill.dc.html: 完成
    static let doneText = DS.TextStyle(size: 17, lineHeight: 22, weight: .semibold, tracking: 0, family: .text, relativeTo: .body, monospacedDigit: false)
}

enum HomeRenderCounts {
    #if DEBUG
    private static let enabled = ProcessInfo.processInfo.arguments.contains("-YubaiLogHomeRenderCounts")
    private static let logger = Logger(subsystem: "app.yubai.personal", category: "HomeRenderCounts")
    @MainActor private static var counts: [String: Int] = [:]
    #endif

    @MainActor static func increment(_ body: String) {
        #if DEBUG
        guard enabled else { return }
        counts[body, default: 0] += 1
        logger.log("\(body, privacy: .public)=\(counts[body, default: 0], privacy: .public)")
        #endif
    }
}
