import SwiftUI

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
    /// Two-line rows at accessibility sizes: the canvas draws 10 / 2 around 30 + 28 pt lines; iOS AX1 lines are taller,
    /// so these keep the drawn 80 pt row. canvas C1-Versions-AX
    static let versionsChevronAX: CGFloat = 18
    static let versionsAXGap: CGFloat = 0
    /// The day heading's 16 pt top, less the extra leading of its AX1 line. measured against canvas C1-Versions-AX
    static let versionsHeaderTopAX: CGFloat = 14.3
    static let versionsAXVertical: CGFloat = 7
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
        FileHandle.standardOutput.write(Data("YubaiRedrawRender \(part)=\(counts[part, default: 0])\n".utf8))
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
