import SwiftUI

/// Motion bookkeeping that is not an animation. Every animation comes from `DSMotion.animation(_:reduceMotion:property:)`.
@MainActor public enum YubaiMotion {
    /// 记下 → the save toast waits this long so it lands after the sheet has left.
    public static let saveToastDelay = 0.380
    /// Half a hop of the brand tag and half a sway of the bamboo shadow (one `SpringKeyframe` each way).
    static let durationTagHopHalf = 0.150
    static let durationSwayHalf = 0.225
    private static var session = MotionSessionState()
    /// First-appearance motion plays once per launch per key.
    public static func hasAppeared(_ key: String) -> Bool { session.contains(key) }
    public static func claim(_ key: String) -> Bool { session.claim(key) }
}
