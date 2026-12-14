import Foundation

/// A draft kept after its sheet closes, with when it was kept. 记一笔: reopened within the
/// lifetime brings back the last amount, category and note; after that it starts empty.
/// Time is measured on the monotonic `ContinuousClock` (keeps counting while the device
/// sleeps), so changing the wall clock neither revives nor expires a draft.
public struct RetainedDraft<Draft> {
    public let draft: Draft
    public let retainedAt: ContinuousClock.Instant

    public init(_ draft: Draft, at instant: ContinuousClock.Instant = .now) {
        self.draft = draft
        self.retainedAt = instant
    }

    /// The draft while less than `lifetime` has passed since it was kept; nil from then on.
    public func draft(at now: ContinuousClock.Instant = .now, lifetime: Duration) -> Draft? {
        let elapsed = retainedAt.duration(to: now)
        return elapsed >= .zero && elapsed < lifetime ? draft : nil
    }
}

extension RetainedDraft: Sendable where Draft: Sendable {}
