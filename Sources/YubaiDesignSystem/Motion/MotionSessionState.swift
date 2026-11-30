import Foundation

/// View lifetimes do not reset first-appearance motion during this process.
struct MotionSessionState {
    private var seen: Set<String> = []
    public func contains(_ key: String) -> Bool { seen.contains(key) }
    @discardableResult public mutating func claim(_ key: String) -> Bool { seen.insert(key).inserted }
    public static func direction(from: Int, to: Int) -> Double { to == from ? 0 : (to > from ? 1 : -1) }
}
