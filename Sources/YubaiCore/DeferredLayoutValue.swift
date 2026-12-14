import Foundation

/// Main-thread geometry observations are delivered after the current update,
/// coalescing repeated values without publishing into an active layout pass.
/// Main-actor isolated: geometry callbacks, the deferred job and `apply` all run on the main thread.
@MainActor public final class DeferredLayoutValue<Value: Equatable> {
    public typealias Job = @MainActor () -> Void
    private let schedule: (@escaping Job) -> Void
    private var pending: (value: Value, apply: @MainActor (Value) -> Void)?
    private var delivered: Value?
    private var scheduled = false
    private var revision = 0

    public init(schedule: @escaping (@escaping Job) -> Void = { job in DispatchQueue.main.async { job() } }) {
        self.schedule = schedule
    }

    public func submit(_ value: Value, apply: @escaping @MainActor (Value) -> Void) {
        guard delivered != value else { pending = nil; return }
        pending = (value, apply)
        guard !scheduled else { return }
        scheduled = true
        let expected = revision
        schedule { [weak self] in
            guard let self, revision == expected else { return }
            scheduled = false
            guard let next = pending else { return }
            pending = nil
            delivered = next.value
            next.apply(next.value)
        }
    }

    public func cancel() {
        revision &+= 1
        pending = nil
        scheduled = false
    }
}
