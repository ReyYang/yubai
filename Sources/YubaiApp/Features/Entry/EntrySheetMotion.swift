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

/// YHU-8 1A: rigid drawer slide driven by `DSMotion.smooth`, interruptible on any frame with velocity handoff.
@MainActor @Observable final class EntrySheetMotion {
    private(set) var offset: CGFloat = 0
    private(set) var flight: SpringFlight?
    private(set) var opacity = 1.0
    private(set) var closing = false
    /// Set once a Reduce Motion / VoiceOver open has settled: VoiceOver focus goes to the sheet's first control.
    private(set) var settledForVoiceOver = false
    /// The opening has settled (spring finished, or the Reduce Motion / VoiceOver fade). A field that brings up
    /// the keyboard focuses only then, so the keyboard does not rise with the drawer.
    private(set) var opened = false
    /// Uptime when the opening spring started. For `EntrySpec.openingTapBlock` after that, a scrim tap is
    /// meant for the sheet still rising into place (tap recognised on lift included), so it must not
    /// close it (产品审计 42). Cleared once the user drags or the sheet closes.
    @ObservationIgnored private var openedAt: TimeInterval?
    /// Whether a scrim tap recognised now may close the sheet.
    var acceptsScrimTap: Bool {
        guard let openedAt else { return true }
        return ProcessInfo.processInfo.systemUptime - openedAt > EntrySpec.openingTapBlock
    }
    @ObservationIgnored private var dragOrigin: CGFloat?
    /// The finger's travel before the sheet took the drag over (the 6 pt decision): not applied, so the sheet
    /// starts from exactly where it was drawn and follows only what the finger does from then on.
    @ObservationIgnored private var dragStartTranslation: CGFloat = 0
    @ObservationIgnored private var sealed = false
    @ObservationIgnored private var height: CGFloat = 0
    @ObservationIgnored private var started: Bool
    @ObservationIgnored private var pendingCompletion: (() -> Void)?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?

    init(settled: Bool) {
        started = settled
        opacity = settled ? 1 : 0
        opened = settled
    }

    /// Something moves this frame: the timelines sample only then.
    var animating: Bool { flight != nil }

    func updateHeight(_ height: CGFloat, reduced: Bool, voiceOver: Bool = false) {
        self.height = height
        guard !started, height > 0 else { return }
        started = true
        if reduced || voiceOver {
            // Under Reduce Motion or VoiceOver nothing slides; drawer and scrim fade in together,
            // then VoiceOver focus goes to the sheet's first control.
            let fade = DSMotion.animation(.entrySheet, reduceMotion: reduced, property: .opacity)
            withAnimation(reduced ? fade?.speed(EntrySpec.fadeSpeed) : fade, completionCriteria: .logicallyComplete) {
                opacity = 1
            } completion: { [weak self] in
                self?.opened = true
                if voiceOver { self?.settledForVoiceOver = true }
            }
        } else {
            offset = height
            opacity = 1
            openedAt = ProcessInfo.processInfo.systemUptime
            EntryRenderDiagnostics.mark("drawer")
            spring(to: 0, velocity: 0)
        }
    }

    /// The whole drawer's current vertical offset from rest.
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

    func drag(_ value: DragGesture.Value) { drag(translation: value.translation.height) }

    /// The finger's vertical travel since it went down; the first call is the takeover.
    func drag(translation: CGFloat) {
        guard !sealed else { return }
        if dragOrigin == nil {
            EntryRenderDiagnostics.mark("drag")
            fadeTask?.cancel()
            pendingCompletion = nil
            if opacity != 1 { withAnimation(nil) { opacity = 1 } }
            let current = position(at: .now)
            dragOrigin = current
            dragStartTranslation = translation
            offset = current
            flight = nil
            closing = false
            openedAt = nil
        }
        let movement = (dragOrigin ?? 0) + translation - dragStartTranslation
        // Spec-Gestures: 向下 1:1；向上橡皮筋 y = 40 × (1 − 1 / (1 + d / 120)).
        offset = movement >= 0 ? movement
            : -EntrySpec.rubberLimit * (1 - 1 / (1 + -movement / EntrySpec.rubberScale))
    }

    func willDismiss(_ value: DragGesture.Value) -> Bool {
        dragOrigin != nil && (offset > EntrySpec.dismissDistance || value.velocity.height > EntrySpec.dismissVelocity)
    }

    /// `canClose` false (unsaved changes): a pull past the threshold springs back like a short one.
    func release(_ value: DragGesture.Value, reduced: Bool, canClose: Bool = true, onClose: @escaping () -> Void) {
        guard dragOrigin != nil else { return }
        let dismiss = canClose && willDismiss(value)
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
        openedAt = nil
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
        if closing { completeClose(fallback: onClose) } else { opened = true }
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
        TimelineView(.animation(paused: !motion.animating)) { tick in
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
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: !motion.animating)) { tick in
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
            motion.updateHeight($0, reduced: reduced, voiceOver: voiceOver)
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

    /// A moment worth timing against the marks (tap harness), without starting a new phase.
    static func event(_ name: String) {
        #if DEBUG
        guard enabled else { return }
        FileHandle.standardOutput.write(Data("YubaiEntryEvent t=\(String(format: "%.3f", ProcessInfo.processInfo.systemUptime)) \(name)\n".utf8))
        #endif
    }

    static func mark(_ next: String) {
        #if DEBUG
        guard enabled else { return }
        let delta = Part.allCases.map { "\($0.rawValue)=\(counts[$0, default: 0] - baseline[$0, default: 0])" }
        let uptime = String(format: "%.3f", ProcessInfo.processInfo.systemUptime)
        let message = "YubaiEntryRender t=\(uptime) \(phase) → \(next) \(delta.joined(separator: " "))"
        logger.notice("\(message, privacy: .public)")
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        baseline = counts
        phase = next
        #endif
    }
}
