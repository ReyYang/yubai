import SwiftUI
import YubaiDesignSystem

/// Batch C1 (旧页面重画 · 第一轮): numbers the canvas draws that have no design token yet.
enum RedrawSpec {
    /// Crossfades that replace content in place: the primary button ignores taps this long. canvas C1-Spec / M42-Open
    static let crossfadeGuard: TimeInterval = 0.25

    // MARK: 锁屏
    /// Brand mark size. canvas C1-Lock
    static let lockBrand: CGFloat = 88
    /// Brand mark's top, from the screen's top edge. canvas C1-Lock
    static let lockBrandTop: CGFloat = 300
    /// The buttons' bottom, from the screen's bottom edge. canvas C1-Lock
    static let lockBottom: CGFloat = 58
    /// Amber bar: its warning icon, and its least height. canvas C1-Lock-Fail
    static let amberIcon: CGFloat = 18
    static let amberBarMin: CGFloat = 54
    /// A disabled primary button. canvas C1-Versions-Restoring / C1-Triage-None
    static let disabledOpacity = 0.4

    // MARK: 账本读不出来
    /// The icon over the title, and the block's top from the screen's top edge. canvas C1-Restore
    static let restoreIcon: CGFloat = 44
    static let restoreTop: CGFloat = 270
    /// Side margin of the title block. canvas C1-Restore
    static let restoreSide: CGFloat = 32
    /// The buttons' bottom, from the screen's bottom edge. canvas C1-Restore
    static let restoreBottom: CGFloat = 44

    // MARK: 恢复版本
    /// Day heading's space to its card. canvas C1-Versions
    static let versionsHeaderBottom: CGFloat = 6
    /// Time column. canvas C1-Versions
    static let versionsTimeColumn: CGFloat = 48
    static let versionsChevron: CGFloat = 14
    /// Two-line rows at accessibility sizes: 10 above and below, 2 between the time and the operation. canvas C1-Versions-AX (v55)
    static let versionsChevronAX: CGFloat = 18
    static let versionsAXGap: CGFloat = 2
    static let versionsAXVertical: CGFloat = 10
    /// Confirm sheet's title row. canvas C1-Versions-Confirm
    static let confirmHeader: CGFloat = 52
    /// Restoring ring on the primary button. canvas C1-Versions-Restoring
    static let spinner: CGFloat = 16
    static let spinnerStroke: CGFloat = 2
    static let spinnerArc: CGFloat = 0.75
    /// Seconds per turn of the ring (not drawn on the canvas; a steady, unhurried turn).
    static let spinnerTurn: TimeInterval = 0.8

    // MARK: 整理分类
    /// Category circles before 全部. canvas C1-Triage
    static let triageCells = 9
    /// Columns from AX1 up. canvas C1-Spec 大字号
    static let triageColumnsAX = 3
    /// Card's top and bottom padding. canvas C1-Triage
    static let triageCardTop: CGFloat = 18
    static let triageCardBottom: CGFloat = 6
    /// The amount's line box, trimmed to where the canvas draws its digits. measured against canvas C1-Triage
    static let triageAmountTrimTop: CGFloat = 0.7
    static let triageAmountTrimBottom: CGFloat = 1.6
    /// 原文's chevron. canvas C1-Triage
    static let triageChevron: CGFloat = 16
    /// Side padding inside a pill button. canvas C1-Triage
    static let buttonSide: CGFloat = 22

    // MARK: 固定收支 (第二轮)
    /// The form starts this far below the sheet's top (grabber and title row above). canvas C1-Plan
    static let planContentTop: CGFloat = 57
    /// Room under the form so its last row scrolls clear of the primary button. canvas C1-Plan
    static let planScrollBottom: CGFloat = 110
    /// The fade over the form above the primary button: its height, and where it turns solid. canvas C1-Plan
    static let planFadeExtent: CGFloat = 120
    static let planFadeSolid: CGFloat = 0.3
    /// Integer digits from which the amount drops from n-spine-lg to t-title. canvas C1-Spec 状态清单
    static let planAmountShrinkDigits = 9
    /// Characters the amount field takes (11 integer digits, the point, two decimals). Money.limit
    static let planAmountInputLimit = 14
    /// Gap between the frequency chips, and 其他's chevron. canvas C1-Plan
    static let planChipGap: CGFloat = 6
    static let planChipChevron: CGFloat = 14
    /// A row value's icon, its gap to the text, and the trailing chevron. canvas C1-Plan-Filled
    static let planRowIcon: CGFloat = 18
    static let planValueGap: CGFloat = 6
    static let planRowChevron: CGFloat = 14
    /// 更多's chevron, also the stepper's − / + glyphs. canvas C1-Plan-Filled-More
    static let planMoreChevron: CGFloat = 16
    /// The stepper's value column. canvas C1-Plan-Filled-More
    static let planStepperValue: CGFloat = 56
    /// Highest 期数 the stepper goes to (the old editor's bound).
    static let planInstallmentsMax = 2400
    /// Day grid columns. canvas C1-Plan-Day
    static let planDayColumns = 7
    /// The 图标 sheet's tiles, and the category glyph in its 自动 tile. canvas C1-Plan-Icon
    static let planIconTile: CGFloat = 52
    static let planIconAutoGlyph: CGFloat = 24
    /// The 图标 sheet stands this far below the safe area's top: tall enough to browse every icon. canvas YHU-14 S1
    static let planIconSheetTop: CGFloat = 56
    /// Tiles per row at accessibility text sizes (5 otherwise, `DSLayout.categoryRow`). canvas YHU-14 S9
    static let planIconColumnsLarge = 4
    /// How far the name tile's 44 pt target reaches past its 36 pt tile on each side. canvas C1-Plus-Spec (热区 44)
    static let planNameTileReach = (DS.Size.tapMin - DS.Size.iconTile) / 2

    // MARK: 拍小票 (第二轮)
    /// The sheet's top sits this far above the safe area's top edge. canvas C1-Receipt (top 52)
    static let receiptAboveSafeArea: CGFloat = 10
    /// The photo card, the paper inside it, and the reading status' distance from its bottom. canvas C1-Receipt-Reading
    static let receiptPhotoExtent: CGFloat = 360
    static let receiptPaperVertical: CGFloat = 28
    static let receiptPaperSide: CGFloat = 60
    static let receiptPaperCorner: CGFloat = 6
    static let receiptStatusBottom: CGFloat = 18
    /// The reading dots: size, the still frame's three levels, and seconds per breath (not drawn; an unhurried pulse).
    static let receiptDot: CGFloat = 8
    static let receiptDotLevels: [Double] = [1, 0.6, 0.3]
    static let receiptBreath: TimeInterval = 1.2
    /// 还没设 AI 密钥: the icon, and the block's top below the title row (250 from the sheet's top). canvas C1-Receipt-NoAI
    static let receiptNoAIIcon: CGFloat = 40
    static let receiptNoAITop: CGFloat = 185
    /// The total block: gap between the total and its line, and its padding. canvas C1-Receipt
    /// The fixture photo: a 250 × 304 slip, eight 7 pt lines 16 apart, 18 in from the sides. canvas C1-Receipt-Reading
    static let receiptFixtureWide: CGFloat = 250
    static let receiptFixtureTall: CGFloat = 304
    static let receiptFixtureLines: [CGFloat] = [0.6, 0.8, 0.7, 0.85, 0.5, 0.75, 0.65, 0.4]
    static let receiptFixtureLine: CGFloat = 7
    static let receiptFixtureLineGap: CGFloat = 16
    static let receiptFixtureInset: CGFloat = 18
    static let receiptTotalGap: CGFloat = 2
    /// Canvas 6, less the 2 pt the rounded 40 pt figure's line box runs taller than the drawn 46.
    static let receiptTotalTop: CGFloat = 4
    static let receiptTotalBottom: CGFloat = 14
    /// A row's checkbox glyph, its category line, and an unchecked row. canvas C1-Receipt / -Picked
    static let receiptCheck: CGFloat = 24
    static let receiptCategoryLine: CGFloat = 22
    static let receiptUncheckedOpacity = 0.55
    /// 合成 1 笔's shop line: icon-to-name gap. canvas C1-Receipt-Merged
    static let receiptShopGap: CGFloat = 10
    /// 记完还能花's line. canvas C1-Receipt
    static let receiptAvailableLine: CGFloat = 30
    /// Photos larger than this are not read. canvas C1-Spec 拍小票
    static let receiptPhotoLimit = 50 * 1024 * 1024
}

/// `-YubaiLogRedrawRenderCounts`: how often the redrawn pages' bodies run (batch C1 per-frame check).
@MainActor enum RedrawRenderCounts {
    #if DEBUG
    private static let enabled = ProcessInfo.processInfo.arguments.contains("-YubaiLogRedrawRenderCounts")
    private static var counts: [String: Int] = [:]
    #endif

    static func hit(_ part: String) {
        #if DEBUG
        guard enabled else { return }
        counts[part, default: 0] += 1
        let time = ProcessInfo.processInfo.systemUptime.formatted(.number.precision(.fractionLength(3)))
        FileHandle.standardOutput.write(Data("YubaiRedrawRender \(part)=\(counts[part, default: 0]) t=\(time)\n".utf8))
        #endif
    }
}

/// M42: while one item or step crossfades into the next (`RedrawSpec.crossfadeGuard`), nothing acts on it.
/// Started in the same change that swaps the content, so no frame takes a tap early; `isOpen` is what actions
/// check (VoiceOver and keyboard activation do not hit-test).
@MainActor @Observable final class CrossfadeGate {
    private(set) var blocked = false
    @ObservationIgnored private var deadline: TimeInterval = 0
    @ObservationIgnored private var release: Task<Void, Never>?

    var isOpen: Bool { ProcessInfo.processInfo.systemUptime >= deadline }

    func start() {
        deadline = ProcessInfo.processInfo.systemUptime + RedrawSpec.crossfadeGuard
        blocked = true
        release?.cancel()
        release = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(RedrawSpec.crossfadeGuard)) } catch { return }
            self?.blocked = false
        }
    }
}

/// Applies a `CrossfadeGate`: no touch while it is shut, and (`disables`) controls off for VoiceOver and
/// keyboards too. Only this modifier re-evaluates when the gate opens or shuts.
struct CrossfadeGated: ViewModifier {
    let gate: CrossfadeGate
    var disables = false

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!gate.blocked)
            .disabled(disables && gate.blocked)
    }
}
