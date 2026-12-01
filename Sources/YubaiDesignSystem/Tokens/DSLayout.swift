import Foundation

/// Item counts describe composition, not geometry.
public enum DSLayout {
    public static let keypadColumns = 4
    public static let digitKeypadColumns = 3
    public static let categoryRow = 5
    static let heroBudgets = 3
    public static let weekdays = 7
    public static let dayGridRows = 4
    /// Segmented labels longer than this stack at accessibility text sizes.
    static let segmentedStackLabel = 3
}
