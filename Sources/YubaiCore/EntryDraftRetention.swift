import Foundation

/// How long an unsaved 记一笔 survives the app lock: the lock only covers the screen,
/// and a draft is dropped only after the app stayed away longer than `lockGrace`.
public enum EntryDraftRetention {
    public static let lockGrace: TimeInterval = 10 * 60

    /// `backgroundedAt == nil` means the app never left, so the draft stays.
    public static func keepsDraft(backgroundedAt: Date?, now: Date) -> Bool {
        guard let backgroundedAt else { return true }
        return now.timeIntervalSince(backgroundedAt) <= lockGrace
    }
}
