import Foundation

/// A draft kept after its sheet closes, with when it was kept. 记一笔: reopened within the
/// lifetime brings back the last amount, category and note; after that it starts empty.
public struct RetainedDraft<Draft> {
    public let draft: Draft
    public let retainedAt: Date

    public init(_ draft: Draft, at date: Date) {
        self.draft = draft
        self.retainedAt = date
    }

    /// The draft while `now` is less than `lifetime` after it was kept; nil from then on,
    /// and nil if the clock went backwards.
    public func draft(at now: Date, lifetime: TimeInterval) -> Draft? {
        let elapsed = now.timeIntervalSince(retainedAt)
        return elapsed >= 0 && elapsed < lifetime ? draft : nil
    }
}
