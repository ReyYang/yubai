import SwiftUI

@MainActor public enum YubaiMotion {
    static let durationFirstLight = 1.4
    static let durationReceiptPrint = 0.32
    // Amount keypad: immediate color/edge feedback, no scale/opacity; release
    // releases with the snappy spring. Prepared system haptics fire at touch-down:
    // light for digits/delete, medium for operators/clear, rigid 0.5 if rejected.
    static let durationInstant = 0.100
    static let durationQuick = 0.160
    static let durationStandard = 0.240
    static let durationDraw = 0.480
    static let durationProgress = 0.320
    static let durationStagger = 0.040
    static let durationThink = 1.600
    static let durationBrandMax = 0.700
    static let durationWash = 1.200
    static let durationDismiss = 0.200
    static let durationRing = 0.600
    static let toastLifetime = 4.0
    public static let saveToastDelay = 0.380
    static let pointDelay = 0.180
    static let ringDelay = 0.420
    static let settle = DSMotion.smoothAnimation
    static let snappy = DSMotion.snappyAnimation
    static let lively = DSMotion.bouncyAnimation
    static let livelySpring = DSMotion.bouncy
    static let snappySpring = DSMotion.snappy
    static let durationTagHopHalf = 0.150
    static let durationSwayHalf = 0.225
    private static var session = MotionSessionState()
    public static func hasAppeared(_ key: String) -> Bool { session.contains(key) }
    public static func claim(_ key: String) -> Bool { session.claim(key) }

    // Compatibility names: duration is retained for callers, never converted to a curve.
    static func easeOut(duration: Double) -> Animation { DSMotion.smoothAnimation }
    static func easeIn(duration: Double) -> Animation { DSMotion.smoothAnimation }
    static func easeInOut(duration: Double) -> Animation { DSMotion.standardAnimation }
    public static let instant = DSMotion.standardAnimation
    public static let quick = DSMotion.standardAnimation
    static let chartGrowth = DSMotion.smoothAnimation
    static let progressFill = DSMotion.smoothAnimation
    static let stagger = DSMotion.smoothAnimation
    static let thinkCycle = DSMotion.Loop.breathe.animation

    public static func number(reduceMotion: Bool) -> Animation { reduceMotion ? DSMotion.reduceMotionAnimation : DSMotion.standardAnimation }
    public static func layout(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : settle }
    public static func control(reduceMotion: Bool) -> Animation { reduceMotion ? DSMotion.reduceMotionAnimation : snappy }
    public static func entrance(reduceMotion: Bool) -> Animation { reduceMotion ? DSMotion.reduceMotionAnimation : DSMotion.smoothAnimation }
    public static func dismiss(reduceMotion: Bool) -> Animation { reduceMotion ? DSMotion.reduceMotionAnimation : DSMotion.smoothAnimation }
    public static func wash(reduceMotion: Bool) -> Animation { reduceMotion ? DSMotion.reduceMotionAnimation : DSMotion.standardAnimation }
    public static func ring(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : DSMotion.bouncyAnimation }
    static func chart(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : chartGrowth }
    public static func progress(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : progressFill }
    static func think(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : thinkCycle }
    static func toastIn(reduceMotion: Bool) -> Animation { reduceMotion ? DSMotion.reduceMotionAnimation : DSMotion.bouncyAnimation }
    public static func toastOut(reduceMotion: Bool) -> Animation { reduceMotion ? DSMotion.reduceMotionAnimation : DSMotion.smoothAnimation }
    static func rise(_ distance: CGFloat, reduceMotion: Bool) -> AnyTransition { reduceMotion ? .opacity : .offset(y: distance).combined(with: .opacity) }
    static func rowTransition(reduceMotion: Bool) -> AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)) }
    static func cardTransition(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: .identity, removal: (reduceMotion ? AnyTransition.opacity : .scale(scale: 0.96).combined(with: .opacity)).animation(dismiss(reduceMotion: reduceMotion)))
    }
    static func toastTransition(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: rise(YubaiSpace.gapGroup, reduceMotion: reduceMotion).animation(toastIn(reduceMotion: reduceMotion)), removal: .opacity.animation(toastOut(reduceMotion: reduceMotion)))
    }
}
