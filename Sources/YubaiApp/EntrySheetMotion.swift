import SwiftUI
import YubaiDesignSystem
#if DEBUG
import OSLog
#endif

struct SpringFlight {
    let start: CGFloat
    let target: CGFloat
    let velocity: CGFloat
    let date = Date()

    func position(at now: Date) -> CGFloat {
        DSMotion.smooth.value(fromValue: start, toValue: target,
                              initialVelocity: velocity, time: max(0, now.timeIntervalSince(date)))
    }

    var duration: TimeInterval {
        DSMotion.smooth.settlingDuration(fromValue: start, toValue: target, initialVelocity: velocity, epsilon: EntrySpec.springEpsilon)
    }
}

@MainActor @Observable final class EntrySheetMotion {
    private(set) var offset: CGFloat = 0
    private(set) var flight: SpringFlight?
    private(set) var opacity = 1.0
    private(set) var closing = false
    /// True while the sheet springs up after opening. A tap on the scrim then is meant for the sheet
    /// still rising into place, so it must not close it (产品审计 42).
    private(set) var opening = false
    /// When the opening spring settled. A tap is recognised on lift, so a press that began while the
    /// sheet was still rising can land just after `opening` clears; it still belongs to the opening.
    @ObservationIgnored private var settledAt: Date?
    /// Whether a scrim tap recognised now may close the sheet.
    var acceptsScrimTap: Bool {
        guard !opening else { return false }
        guard let settledAt else { return true }
        return Date.now.timeIntervalSince(settledAt) > EntrySpec.scrimTapGrace
    }
    @ObservationIgnored private var dragOrigin: CGFloat?
    @ObservationIgnored private var sealed = false
    @ObservationIgnored private var height: CGFloat = 0
    @ObservationIgnored private var started: Bool
    @ObservationIgnored private var pendingCompletion: (() -> Void)?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?

    init(settled: Bool) {
        started = settled
        opacity = settled ? 1 : 0
    }

    func updateHeight(_ height: CGFloat, reduced: Bool) {
        self.height = height
        guard !started, height > 0 else { return }
        started = true
        if reduced {
            withAnimation(DSMotion.animation(.entrySheet, reduceMotion: reduced, property: .opacity)?.speed(EntrySpec.fadeSpeed)) { opacity = 1 }
        } else {
            offset = height
            opacity = 1
            opening = true
            spring(to: 0, velocity: 0)
        }
    }

    func position(at date: Date) -> CGFloat { flight?.position(at: date) ?? offset }
    /// A finger is on the sheet: everything follows it with no animation.
    var dragging: Bool { dragOrigin != nil }

    /// Spec-Gestures: 遮罩透明度 = 1 − y / 520. One denominator while pulled and after release,
    /// so letting go never makes the scrim jump; a sheet shorter than 520 fades out by its own height.
    func scrimProgress(at date: Date) -> Double {
        guard height > 0 else { return 1 }
        let y = max(0, position(at: date))
        return Double(1 - min(1, y / min(height, EntrySpec.scrimFadeDistance)))
    }

    func drag(_ value: DragGesture.Value) {
        guard !sealed else { return }
        if dragOrigin == nil {
            EntryRenderDiagnostics.mark("drag")
            fadeTask?.cancel()
            pendingCompletion = nil
            if opacity != 1 { withAnimation(nil) { opacity = 1 } }
            let current = position(at: .now)
            dragOrigin = current
            offset = current
            flight = nil
            closing = false
            opening = false
        }
        let movement = (dragOrigin ?? 0) + value.translation.height
        // Spec-Gestures: 向下 1:1；向上橡皮筋 y = 40 × (1 − 1 / (1 + d / 120)).
        offset = movement >= 0 ? movement
            : -EntrySpec.rubberLimit * (1 - 1 / (1 + -movement / EntrySpec.rubberScale))
    }

    func willDismiss(_ value: DragGesture.Value) -> Bool {
        dragOrigin != nil && (offset > EntrySpec.dismissDistance || value.velocity.height > EntrySpec.dismissVelocity)
    }

    func release(_ value: DragGesture.Value, reduced: Bool, onClose: @escaping () -> Void) {
        guard dragOrigin != nil else { return }
        let dismiss = willDismiss(value)
        dragOrigin = nil
        let speed = value.velocity.height
        if dismiss {
            close(reduced: reduced, velocity: speed, onClose: onClose)
        } else if reduced {
            // Reduced motion: the sheet lands back at rest at once; the scrim fades back (EntryScrimView).
            withAnimation(DSMotion.animation(.entrySheet, reduceMotion: reduced)) { offset = 0 }
            EntryRenderDiagnostics.mark("settled")
        } else {
            spring(to: 0, velocity: offset < 0 ? 0 : speed)
        }
    }

    /// A drag the system cancelled never reaches `release`; go back to rest from where it is.
    func settleIfDragging(reduced: Bool) {
        guard dragOrigin != nil else { return }
        dragOrigin = nil
        if reduced { withAnimation(DSMotion.animation(.entrySheet, reduceMotion: reduced)) { offset = 0 } } else { spring(to: 0, velocity: 0) }
    }

    func close(reduced: Bool, velocity: CGFloat = 0, sealed: Bool = false, onClose: @escaping () -> Void) {
        guard !closing else { return }
        dragOrigin = nil
        closing = true
        opening = false
        self.sealed = sealed
        pendingCompletion = onClose
        if reduced {
            flight = nil
            withAnimation(DSMotion.animation(.entrySheet, reduceMotion: reduced, property: .opacity)?.speed(EntrySpec.fadeSpeed)) { opacity = 0 }
            fadeTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(EntrySpec.reduceMotionDuration)) }
                catch { return }
                self?.completeClose()
            }
        } else {
            spring(to: height + EntrySpec.dismissOvershoot, velocity: velocity)
        }
    }

    func duration(of current: SpringFlight) -> TimeInterval {
        closing ? min(current.duration, EntrySpec.saveCloseDuration) : current.duration
    }

    func finish(_ current: SpringFlight, onClose: () -> Void) {
        guard flight?.date == current.date else { return }
        offset = current.target
        flight = nil
        if opening { settledAt = .now }
        opening = false
        if closing { completeClose(fallback: onClose) }
    }

    private func completeClose(fallback: () -> Void = {}) {
        let action = pendingCompletion
        pendingCompletion = nil
        if let action { action() } else { fallback() }
    }

    private func spring(to target: CGFloat, velocity: CGFloat) {
        offset = position(at: .now)
        EntryRenderDiagnostics.mark("flight")
        flight = SpringFlight(start: offset, target: target, velocity: velocity)
    }
}

struct EntryScrimView: View {
    @Environment(\.dsReduceMotion) private var reduceMotion
    let motion: EntrySheetMotion
    let color: Color
    let close: () -> Void

    var body: some View {
        TimelineView(.animation(paused: motion.flight == nil)) { tick in
            let _ = EntryRenderDiagnostics.hit(.scrim)
            let progress = motion.scrimProgress(at: tick.date)
            color.opacity(progress * motion.opacity)
                // Reduce Motion: the sheet jumps back on release, so only the scrim fades back.
                .animation(reduceMotion && !motion.dragging ? DSMotion.animation(.entrySheet, reduceMotion: reduceMotion, property: .opacity) : nil, value: progress)
                .contentShape(Rectangle())
                .onTapGesture { if motion.acceptsScrimTap { close() } }
                // Once the sheet starts closing the scrim is on its way out: the next tap goes to the page
                // underneath (产品审计 4).
                .allowsHitTesting(!motion.closing)
                .accessibilityHidden(true)
        }
    }
}

/// The content is built before this modifier. Only the transform samples motion.
struct EntrySheetPositionModifier: ViewModifier {
    let motion: EntrySheetMotion
    let reduced: Bool
    let onClose: () -> Void
    var tracksOverview = false
    /// What shows under the sheet when it is pulled above its rest position.
    var fill = DS.Color.tray

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: motion.flight == nil)) { tick in
            let _ = EntryRenderDiagnostics.hit(.sheetTransform)
            let _ = tracksOverview ? OverviewRenderCounts.hit("overviewSheetTransform") : ()
            let y = motion.position(at: tick.date)
            content
                .offset(y: y)
                .background(alignment: .bottom) {
                    if y < 0 { fill.frame(height: -y).allowsHitTesting(false) }
                }
                .opacity(motion.opacity)
                // A closing sheet is leaving: touches go to what it uncovers, not to the sheet (产品审计 4).
                .allowsHitTesting(!motion.closing)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) {
            motion.updateHeight($0, reduced: reduced)
        }
        .task(id: motion.flight?.date) {
            guard let flight = motion.flight else { return }
            do { try await Task.sleep(for: .seconds(motion.duration(of: flight))) }
            catch { return }
            EntryRenderDiagnostics.mark("settling")
            motion.finish(flight, onClose: onClose)
            // Read the boundary separately from the spring frames.
            await Task.yield()
            EntryRenderDiagnostics.mark("settled")
        }
    }
}

@MainActor enum EntryRenderDiagnostics {
    enum Part: String, CaseIterable {
        case sheetBody, amountBlock, caret, categoryRow, subRow, pillsRow, effectLine, balanceLine, keypad, scrim, sheetTransform, categoryPanel
    }

    #if DEBUG
    private static let enabled = ProcessInfo.processInfo.arguments.contains("-YubaiLogRenderCounts")
    private static let logger = Logger(subsystem: "app.yubai.personal", category: "EntryRenderCounts")
    private static var counts: [Part: Int] = [:]
    private static var baseline: [Part: Int] = [:]
    private static var phase = "initial"
    #endif

    static func hit(_ part: Part) {
        #if DEBUG
        if enabled { counts[part, default: 0] += 1 }
        #endif
    }

    static func mark(_ next: String) {
        #if DEBUG
        guard enabled else { return }
        let delta = Part.allCases.map { "\($0.rawValue)=\(counts[$0, default: 0] - baseline[$0, default: 0])" }
        let message = "YubaiEntryRender \(phase) → \(next) \(delta.joined(separator: " "))"
        logger.notice("\(message, privacy: .public)")
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        baseline = counts
        phase = next
        #endif
    }
}
