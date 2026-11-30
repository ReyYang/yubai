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
        public static let animation = snappyAnimation
        public static let haptic: SensoryFeedback = .impact(weight: .light)
    }

    public enum Role: CaseIterable {
        /// 分段 / 类型标签的滑块。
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
    public static let reduceMotionAllowed = ["opacity"]
    /// Reduced motion: callers MUST apply the opacity animation to opacity only.
    /// Movement, scale, rotation and numeric replacement must jump immediately.
    /// Sheet returns nil because the native presenter owns its spring.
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
