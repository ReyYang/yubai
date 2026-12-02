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
    /// M42: while the sheet opens, its base is revealed from the bottom and the content holds its final
    /// position. The spring then drives the reveal edge, not the sheet; a grab or a close turns what is left
    /// of the reveal into a whole-sheet offset first, so the edge never jumps.
    private(set) var revealing = false
    /// Opened by the reveal: only the content fades (in, or on a grab); the base stays opaque. Off for a
    /// Reduce Motion / VoiceOver open and for a Reduce Motion close, where the whole sheet fades.
    private(set) var contentFades = false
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
    @ObservationIgnored private var sealed = false
    @ObservationIgnored private var height: CGFloat = 0
    @ObservationIgnored private var started: Bool
    @ObservationIgnored private var pendingCompletion: (() -> Void)?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private let reveals: Bool

    /// `reveals`: open by the M42 reveal (the entry sheet). Other sheets still rise whole.
    init(settled: Bool, reveals: Bool = false) {
        started = settled
        self.reveals = reveals
        opacity = settled ? 1 : 0
    }

    func updateHeight(_ height: CGFloat, reduced: Bool, voiceOver: Bool = false) {
        self.height = height
        guard !started, height > 0 else { return }
        started = true
        if reduced || (reveals && voiceOver) {
            // M42: under Reduce Motion or VoiceOver nothing moves; base, scrim and content fade in together,
            // then VoiceOver lands on the sheet's first element.
            let fade = DSMotion.animation(.entrySheet, reduceMotion: reduced, property: .opacity)
            withAnimation(reduced ? fade?.speed(EntrySpec.fadeSpeed) : fade, completionCriteria: .logicallyComplete) {
                opacity = 1
            } completion: {
                if voiceOver { AccessibilityNotification.ScreenChanged(nil).post() }
            }
        } else if reveals {
            offset = height
            revealing = true
            contentFades = true
            openedAt = ProcessInfo.processInfo.systemUptime
            EntryRenderDiagnostics.mark("reveal")
            withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity)) { opacity = 1 }
            flight = SpringFlight(start: height, target: 0, velocity: 0)
        } else {
            offset = height
            opacity = 1
            openedAt = ProcessInfo.processInfo.systemUptime
            spring(to: 0, velocity: 0)
        }
    }

    /// Where the spring (or the finger) has the moving edge: the reveal edge while revealing, else the sheet.
    private func edge(at date: Date) -> CGFloat { flight?.position(at: date) ?? offset }
    /// The whole sheet's offset. 0 while revealing: the content holds its final position.
    func position(at date: Date) -> CGFloat { revealing ? 0 : edge(at: date) }
    /// How far below the sheet's top the revealed base starts; 0 once it is whole.
    func revealOffset(at date: Date) -> CGFloat { revealing ? max(0, edge(at: date)) : 0 }

    /// Grabbed or closed mid-reveal: what is left of the reveal becomes a whole-sheet offset, and the content
    /// finishes fading in quickly.
    private func absorbReveal() {
        guard revealing else { return }
        offset = edge(at: .now)
        flight = nil
        revealing = false
        if opacity != 1 { withAnimation(DSMotion.animation(.control, reduceMotion: false, property: .opacity)) { opacity = 1 } }
    }
    /// A finger is on the sheet: everything follows it with no animation.
    var dragging: Bool { dragOrigin != nil }

    /// Spec-Gestures: 遮罩透明度 = 1 − y / 520. One denominator while pulled and after release,
    /// so letting go never makes the scrim jump; a sheet shorter than 520 fades out by its own height.
    func scrimProgress(at date: Date) -> Double {
        guard height > 0 else { return 1 }
        let y = max(0, edge(at: date))
        return Double(1 - min(1, y / min(height, EntrySpec.scrimFadeDistance)))
    }

    func drag(_ value: DragGesture.Value) {
        guard !sealed else { return }
        if dragOrigin == nil {
            EntryRenderDiagnostics.mark("drag")
            fadeTask?.cancel()
            pendingCompletion = nil
            absorbReveal()
            if opacity != 1 { withAnimation(nil) { opacity = 1 } }
            let current = position(at: .now)
            dragOrigin = current
            offset = current
            flight = nil
            closing = false
            openedAt = nil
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
        absorbReveal()
        dragOrigin = nil
        closing = true
        openedAt = nil
        self.sealed = sealed
        pendingCompletion = onClose
        if reduced {
            flight = nil
            contentFades = false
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
        revealing = false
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
            // A revealing sheet's scrim follows the base alone; the content's fade is not the scrim's.
            color.opacity(progress * (motion.revealing ? 1 : motion.opacity))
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
    /// M42 reveal: the sheet's base colour, drawn at full opacity under the fading content.
    var base: Color? = nil
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: motion.flight == nil)) { tick in
            let _ = EntryRenderDiagnostics.hit(.sheetTransform)
            let _ = tracksOverview ? OverviewRenderCounts.hit("overviewSheetTransform") : ()
            let y = motion.position(at: tick.date)
            let reveal = motion.revealOffset(at: tick.date)
            content
                .opacity(motion.contentFades ? motion.opacity : 1)
                .modifier(EntryRevealMask(base: base, inset: reveal))
                .offset(y: y)
                .background(alignment: .bottom) {
                    if y < 0 { fill.frame(height: -y).allowsHitTesting(false) }
                }
                .opacity(motion.contentFades ? 1 : motion.opacity)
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

/// M42: the opaque base under the fading content, shown from the reveal edge down; touches land only on the
/// revealed part. Sheets without a base are left alone.
private struct EntryRevealMask: ViewModifier {
    let base: Color?
    let inset: CGFloat

    func body(content: Content) -> some View {
        if let base {
            content
                .background { EntryRevealShape(inset: 0).fill(base) }
                // Settled, the mask lets everything through: nothing the content draws past its frame is cut.
                .mask { EntryRevealShape(inset: inset, unbounded: inset <= 0) }
                // What is not revealed yet takes no touch. A per-frame `.contentShape` on the content would
                // cancel a tap already landing below the edge, so a separate catcher covers the hidden part:
                // like the scrim there, inside #147's block it does nothing.
                .overlay(alignment: .top) {
                    if inset > 0 {
                        Color.clear
                            .frame(height: inset)
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                EntryRenderDiagnostics.event("tapAboveEdge y=\(Int(location.y)) edge=\(Int(inset))")
                            }
                            .accessibilityHidden(true)
                    }
                }
        } else {
            content
        }
    }
}

/// The sheet's top-rounded outline from `inset` down.
struct EntryRevealShape: Shape {
    var inset: CGFloat
    var unbounded = false

    func path(in rect: CGRect) -> Path {
        if unbounded { return Path(rect.insetBy(dx: -rect.width, dy: -rect.height)) }
        var area = rect
        area.origin.y += inset
        area.size.height = max(0, rect.height - inset)
        return UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous).path(in: area)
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

    /// A moment worth timing against the marks (M42 tap harness), without starting a new phase.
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
