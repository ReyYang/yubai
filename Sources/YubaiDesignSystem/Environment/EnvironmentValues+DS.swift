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
}
