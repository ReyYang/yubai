import SwiftUI

private struct DSAnimationsEnabledKey: EnvironmentKey { static let defaultValue = true }

private struct DSReduceMotionOverrideKey: EnvironmentKey { static let defaultValue: Bool? = nil }

extension EnvironmentValues {
    /// Snapshot rendering freezes loops and entrances without pretending Reduce Motion is on.
    public var dsAnimationsEnabled: Bool {
        get { self[DSAnimationsEnabledKey.self] }
        set { self[DSAnimationsEnabledKey.self] = newValue }
    }
    public var dsReduceMotionOverride: Bool? {
        get { self[DSReduceMotionOverrideKey.self] }
        set { self[DSReduceMotionOverrideKey.self] = newValue }
    }
    /// The one Reduce Motion every view reads: an explicit override (snapshots, scripted UI tests),
    /// then the simulator UI-test switch, then the system setting.
    public var dsReduceMotion: Bool {
        if let dsReduceMotionOverride { return dsReduceMotionOverride }
        #if DEBUG && targetEnvironment(simulator)
        if DSUITestHooks.reduceMotion { return true }
        #endif
        return accessibilityReduceMotion
    }
}
