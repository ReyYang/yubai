// 由 scripts/generate-design-tokens.py 从 design-tokens.json 生成，不要手改。
import SwiftUI

public enum DSMotion {
    public struct SpringToken {
        public let mass: Double
        public let stiffness: Double
        public let damping: Double
        public var spring: Spring { Spring(mass: mass, stiffness: stiffness, damping: damping) }
    }
    /// 按压、切换、勾选、箭头旋转。
    public static let snappy = Spring(mass: 1, stiffness: 300, damping: 22)
    public static let snappyToken = SpringToken(mass: 1, stiffness: 300, damping: 22)
    public static let snappyAnimation: Animation = .spring(snappy)
    /// 面板、位移、分段滑块、列表入场（零回弹）。
    public static let smooth = Spring(mass: 1, stiffness: 200, damping: 28)
    public static let smoothToken = SpringToken(mass: 1, stiffness: 200, damping: 28)
    public static let smoothAnimation: Animation = .spring(smooth)
    /// 常规状态过渡：颜色、展开收起、数字换位、柱子长出。
    public static let standard = Spring(mass: 1, stiffness: 130, damping: 14)
    public static let standardToken = SpringToken(mass: 1, stiffness: 130, damping: 14)
    public static let standardAnimation: Animation = .spring(standard)
    /// 完成、弹出反馈：记下成功、浮动卡出现。
    public static let bouncy = Spring(mass: 1, stiffness: 180, damping: 12)
    public static let bouncyToken = SpringToken(mass: 1, stiffness: 180, damping: 12)
    public static let bouncyAnimation: Animation = .spring(bouncy)

    public static func interpolating(_ s: SpringToken) -> Animation {
        .interpolatingSpring(mass: s.mass, stiffness: s.stiffness, damping: s.damping, initialVelocity: 0)
    }

    public enum Press {
        public static let scale: CGFloat = 0.97
        public static let haptic: SensoryFeedback = .impact(weight: .light)
    }

    public enum Role: CaseIterable {
        /// 记一笔类型标签下的滑块（DSSegmented 的选中块用 control）。
        case segmentedThumb
        /// 抽屉展开收起。
        case accordion
        /// 抽屉箭头转向。
        case chevronRotate
        /// 账单行首次出现：上移 8pt 淡入，每行晚 0.04s 开始（只是起步延迟，不是时长）。
        case rowEnter
        /// 日线柱首次长出。
        case barGrow
        /// 数字变化：.contentTransition(.numericText())，只换变了的位。
        case number
        /// 浮动账单卡出现（缩放 0.96 → 1 + 淡入）。
        case floatCard
        /// 底部弹窗用系统 .sheet 自带弹簧，不自定义。
        case sheet
        /// 按压：可点的块按下缩到 0.97、松手回弹。减弱动态效果时改为变暗，按透明度处理。
        case press
        /// 按压变暗：旧按钮样式按下透明度 0.75。
        case pressDim
        /// 控件切换：开关、分段、勾选框、日历翻月、选中态。
        case control
        /// 菜单与气泡：长按菜单、常用菜单、抽屉气泡出现和收起。
        case menu
        /// 版面变化：面板进出、步骤切换、展开区域、列表插删、搜索态切换。
        case layout
        /// 替用户滚动：回到顶部、跳到最新一条。
        case scroll
        /// 进度与描线：进度条、余额线从左画到右。
        case progress
        /// 原地换状态：标签页内容、选中颜色、提示行、高亮洗白、键的可用态。
        case stateChange
        /// 弹出反馈：提示条出现、确认框出现、小菜单弹出、记一笔按钮松手回弹。
        case popIn
        /// 离开：提示条、浮动卡、卡片消失。
        case dismiss
        /// 自绘的记一笔 / 全景半屏：正常模式跟手、松手按 smooth 弹簧回弹；减弱动态效果时只淡入淡出，松手位置直接回到原位，遮罩淡回。
        case entrySheet

        public var animation: Animation? {
            switch self {
            case .segmentedThumb: smoothAnimation
            case .accordion: standardAnimation
            case .chevronRotate: snappyAnimation
            case .rowEnter: smoothAnimation
            case .barGrow: standardAnimation
            case .number: standardAnimation
            case .floatCard: bouncyAnimation
            case .sheet: nil
            case .press: snappyAnimation
            case .pressDim: standardAnimation
            case .control: snappyAnimation
            case .menu: snappyAnimation
            case .layout: smoothAnimation
            case .scroll: smoothAnimation
            case .progress: smoothAnimation
            case .stateChange: standardAnimation
            case .popIn: bouncyAnimation
            case .dismiss: smoothAnimation
            case .entrySheet: smoothAnimation
            }
        }
        public var staggerDelay: Double {
            switch self {
            case .rowEnter: 0.04
            case .barGrow: 0.012
            default: 0
            }
        }
        public var offsetY: CGFloat {
            switch self {
            case .rowEnter: 8
            default: 0
            }
        }
        public var initialScale: CGFloat {
            switch self {
            case .floatCard: 0.96
            default: 1
            }
        }
    }

    public enum Property { case movement, opacity }
    public static let reduceMotionAnimation: Animation = .spring(smooth)
    /// The one entry for every animation: name the change by its role where the state changes.
    /// Normal motion: the role's spring (sheet is nil: the native presenter owns its spring).
    /// Reduced motion is decided here and nowhere else. `property` says what the change still does then:
    /// `.movement` (offset, scale, rotation, size, scroll, numeric replacement) jumps to its end state;
    /// `.opacity` (opacity, color, a crossfade between contents) crossfades with `reduceMotionAnimation`.
    /// Where the state changes, pass `.movement`: a crossfading transaction would drag layout along.
    /// A view that should still fade carries it on its own transition:
    /// `.transition(t.animation(DSMotion.animation(role, reduceMotion:, property: .opacity)))`.
    /// `.opacity` on `.animation(_:value:)` is only for a single view whose change is colour or opacity alone.
    public static func animation(_ role: Role, reduceMotion: Bool) -> Animation? {
        animation(role, reduceMotion: reduceMotion, property: .movement)
    }
    public static func animation(_ role: Role, reduceMotion: Bool, property: Property) -> Animation? {
        if reduceMotion { return property == .opacity ? reduceMotionAnimation : nil }
        return role.animation
    }

    public enum Haptic {
        public static let save: SensoryFeedback = .success
        public static let overspend: SensoryFeedback = .warning
        public static let toggle: SensoryFeedback = .selection
    }

    public struct LoopToken {
        public let phases: [Double]
        public let property: String
        public let spring: Spring
        public let hold: Double
        public var animation: Animation { .spring(spring).delay(hold) }
    }
    public enum Loop {
        /// AI 正在想、读取中。
        public static let breathe = LoopToken(phases: [1.0, 0.55], property: "opacity", spring: smooth, hold: 0.6)
        /// 骨架屏扫光。
        public static let shimmer = LoopToken(phases: [-1.0, 1.0], property: "offsetX", spring: smooth, hold: 0.4)
    }
}
