import Foundation
import SwiftUI
import Observation

public struct DSSheet<Content: View>: View {
    public let title: String
    @ViewBuilder public var content: () -> Content
    public var body: some View {
        VStack(spacing: DS.Space.s16) {
            Text(title).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                .frame(maxWidth: .infinity, minHeight: DS.Size.tapMin)
            content()
        }.padding(DS.Space.s16).dsFillWidth().background(DS.Color.bg)
    }
    public init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }
}

/// Presentation height mode for unified self-drawn drawers (YHU-11 #7 / 5A).
public enum DSDrawerStyle: Sendable {
    /// Content-sized bottom drawer (capped to screen height with scroll fallback).
    case fitted
    /// Full-height drawer starting cleanly below the top safe area.
    case tall
}

/// Reference handle exposed via `@Environment(\.dsDrawerDismiss)` so controls inside any drawer
/// close smoothly with the unified `DSMotion.smooth` exit spring.
@MainActor public final class DSDrawerDismiss {
    private var handler: (() -> Void)?
    public init(_ handler: (() -> Void)? = nil) { self.handler = handler }
    public func callAsFunction() { handler?() }
    func update(_ handler: (() -> Void)?) { self.handler = handler }
}

private struct DSDrawerDismissKey: EnvironmentKey {
    static let defaultValue: DSDrawerDismiss? = nil
}

private struct DSDrawerHostKey: EnvironmentKey {
    static let defaultValue: DSDrawerHostState? = nil
}

extension EnvironmentValues {
    public var dsDrawerDismiss: DSDrawerDismiss? {
        get { self[DSDrawerDismissKey.self] }
        set { self[DSDrawerDismissKey.self] = newValue }
    }
    var dsDrawerHost: DSDrawerHostState? {
        get { self[DSDrawerHostKey.self] }
        set { self[DSDrawerHostKey.self] = newValue }
    }
}

// MARK: Drawer Physics (mirrors EntrySheetMotion using DSMotion.smooth)

private struct DSDrawerFlight {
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

@MainActor @Observable private final class DSDrawerMotion {
    private(set) var offset: CGFloat = 0
    private(set) var flight: DSDrawerFlight?
    private(set) var opacity = 1.0
    private(set) var closing = false
    @ObservationIgnored private var openedAt: TimeInterval?
    @ObservationIgnored private var dragOrigin: CGFloat?
    @ObservationIgnored private var dragStartTranslation: CGFloat = 0
    @ObservationIgnored private var height: CGFloat = 0
    @ObservationIgnored private var started: Bool
    @ObservationIgnored private var pendingCompletion: (() -> Void)?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?

    init(settled: Bool = false) {
        started = settled
        opacity = settled ? 1 : 0
    }

    var animating: Bool { flight != nil }
    var dragging: Bool { dragOrigin != nil }

    var acceptsScrimTap: Bool {
        guard let openedAt else { return true }
        return ProcessInfo.processInfo.systemUptime - openedAt > EntrySpec.openingTapBlock
    }

    func updateHeight(_ height: CGFloat, reduced: Bool, voiceOver: Bool) {
        self.height = height
        guard !started, height > 0 else { return }
        started = true
        if reduced || voiceOver {
            let fade = DSMotion.animation(.entrySheet, reduceMotion: reduced, property: .opacity)
            withAnimation(reduced ? fade?.speed(EntrySpec.fadeSpeed) : fade) { opacity = 1 }
        } else {
            offset = height
            opacity = 1
            openedAt = ProcessInfo.processInfo.systemUptime
            spring(to: 0, velocity: 0)
        }
    }

    func position(at date: Date) -> CGFloat { flight?.position(at: date) ?? offset }

    func scrimProgress(at date: Date) -> Double {
        guard height > 0 else { return 1 }
        let y = max(0, position(at: date))
        return Double(1 - min(1, y / min(height, EntrySpec.scrimFadeDistance)))
    }

    func drag(_ value: DragGesture.Value) {
        let translation = value.translation.height
        if dragOrigin == nil {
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
        offset = movement >= 0 ? movement
            : -EntrySpec.rubberLimit * (1 - 1 / (1 + -movement / EntrySpec.rubberScale))
    }

    func release(_ value: DragGesture.Value, reduced: Bool, onClose: @escaping () -> Void) {
        guard dragOrigin != nil else { return }
        let shouldDismiss = offset > EntrySpec.dismissDistance || value.velocity.height > EntrySpec.dismissVelocity
        dragOrigin = nil
        let speed = value.velocity.height
        if shouldDismiss {
            close(reduced: reduced, velocity: speed, onClose: onClose)
        } else if reduced {
            withAnimation(DSMotion.animation(.entrySheet, reduceMotion: reduced)) { offset = 0 }
        } else {
            spring(to: 0, velocity: offset < 0 ? 0 : speed)
        }
    }

    func settleIfDragging(reduced: Bool) {
        guard dragOrigin != nil else { return }
        dragOrigin = nil
        if reduced { withAnimation(DSMotion.animation(.entrySheet, reduceMotion: reduced)) { offset = 0 } }
        else { spring(to: 0, velocity: 0) }
    }

    func close(reduced: Bool, velocity: CGFloat = 0, onClose: @escaping () -> Void) {
        guard !closing else { return }
        dragOrigin = nil
        closing = true
        openedAt = nil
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
            spring(to: max(height, EntrySpec.dismissDistance) + EntrySpec.dismissOvershoot, velocity: velocity)
        }
    }

    func duration(of current: DSDrawerFlight) -> TimeInterval {
        closing ? min(current.duration, EntrySpec.saveCloseDuration) : current.duration
    }

    func finish(_ current: DSDrawerFlight, onClose: () -> Void) {
        guard flight?.date == current.date else { return }
        offset = current.target
        flight = nil
        if closing { completeClose(fallback: onClose) }
    }

    private func completeClose(fallback: () -> Void = {}) {
        let action = pendingCompletion
        pendingCompletion = nil
        if let action { action() } else { fallback() }
    }

    private func spring(to target: CGFloat, velocity: CGFloat) {
        offset = position(at: .now)
        flight = DSDrawerFlight(start: offset, target: target, velocity: velocity)
    }
}

// MARK: Root Drawer Host Stack

@MainActor fileprivate final class DSDrawerEntry: Identifiable {
    let id: UUID
    let style: DSDrawerStyle
    let motion: DSDrawerMotion
    let content: AnyView
    let finishClose: () -> Void

    init(id: UUID, style: DSDrawerStyle, settled: Bool, content: AnyView, finishClose: @escaping () -> Void) {
        self.id = id
        self.style = style
        self.motion = DSDrawerMotion(settled: settled)
        self.content = content
        self.finishClose = finishClose
    }
}

@MainActor @Observable public final class DSDrawerHostState {
    fileprivate private(set) var entries: [DSDrawerEntry] = []

    public init() {}

    func present(id: UUID, style: DSDrawerStyle, settled: Bool, content: AnyView, onClose: @escaping () -> Void) {
        let entry = DSDrawerEntry(id: id, style: style, settled: settled, content: content) { [weak self] in
            self?.entries.removeAll { $0.id == id }
            onClose()
        }
        entries.append(entry)
    }

    func close(id: UUID, reduced: Bool) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        entry.motion.close(reduced: reduced, onClose: entry.finishClose)
    }

    func removeImmediately(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    public func clearAll() {
        let pending = entries
        entries.removeAll()
        for entry in pending { entry.finishClose() }
    }
}

private struct DSDrawerOverlayView: View {
    let style: DSDrawerStyle
    let motion: DSDrawerMotion
    let content: AnyView
    let onFinishClose: () -> Void
    @Environment(\.dsReduceMotion) private var dsReduceMotion
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var dismissHandle = DSDrawerDismiss()
    @GestureState private var dragging = false

    private var reduced: Bool { !animationsEnabled || dsReduceMotion }

    var body: some View {
        GeometryReader { geo in
            let safeBottom = geo.safeAreaInsets.bottom
            let maxDrawerHeight = max(DS.Size.buttonH, geo.size.height + safeBottom)
            ZStack(alignment: .bottom) {
                scrim
                drawerContainer(safeBottom: safeBottom, maxDrawerHeight: maxDrawerHeight)
                    .background(DS.Color.bg)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous))
                    .simultaneousGesture(fittedDragGesture, including: style == .fitted ? .all : .subviews)
                    .modifier(DSDrawerPositionModifier(motion: motion, reduced: reduced, voiceOver: voiceOver, onClose: onFinishClose))
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape, requestClose)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .environment(\.dsDrawerDismiss, dismissHandle)
        .environment(\.yubaiSheetSurface, true)
        .onAppear { dismissHandle.update(requestClose) }
        .onChange(of: dragging) { _, active in
            if !active { motion.settleIfDragging(reduced: reduced) }
        }
    }

    private var fittedDragGesture: some Gesture {
        DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                if value.translation.height > 0 || motion.dragging { motion.drag(value) }
            }
            .onEnded { value in
                guard motion.dragging else { return }
                motion.release(value, reduced: reduced, onClose: onFinishClose)
            }
    }

    private var scrim: some View {
        TimelineView(.animation(paused: !motion.animating)) { tick in
            let progress = motion.scrimProgress(at: tick.date)
            DS.Color.scrim.opacity(progress * motion.opacity)
                .animation(reduced && !motion.dragging ? DSMotion.animation(.entrySheet, reduceMotion: reduced, property: .opacity) : nil, value: progress)
                .contentShape(Rectangle())
                .onTapGesture { if motion.acceptsScrimTap { requestClose() } }
                .allowsHitTesting(!motion.closing)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }

    private var grabberBar: some View {
        Capsule(style: .continuous)
            .fill(DS.Color.chevron)
            .frame(width: EntrySpec.grabberWidth, height: EntrySpec.grabberHeight)
            .frame(maxWidth: .infinity)
            .padding(.top, DS.Space.s8)
            .padding(.bottom, DS.Space.s4)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { motion.drag($0) }
                    .onEnded { motion.release($0, reduced: reduced, onClose: onFinishClose) }
            )
            .accessibilityHidden(true)
    }

    @ViewBuilder private func drawerContainer(safeBottom: CGFloat, maxDrawerHeight: CGFloat) -> some View {
        if style == .tall {
            VStack(spacing: .zero) {
                grabberBar
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .safeAreaPadding(.bottom, safeBottom)
            }
            .frame(maxWidth: .infinity, maxHeight: maxDrawerHeight, alignment: .top)
        } else {
            ViewThatFits(in: .vertical) {
                VStack(spacing: .zero) {
                    grabberBar
                    content
                        .padding(.bottom, safeBottom)
                }
                VStack(spacing: .zero) {
                    grabberBar
                    ScrollView {
                        content
                            .padding(.bottom, safeBottom)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                }
                .frame(maxHeight: maxDrawerHeight)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func requestClose() {
        motion.close(reduced: reduced, onClose: onFinishClose)
    }
}

private struct DSDrawerPositionModifier: ViewModifier {
    let motion: DSDrawerMotion
    let reduced: Bool
    let voiceOver: Bool
    let onClose: () -> Void

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: !motion.animating)) { tick in
            let y = motion.position(at: tick.date)
            content
                .offset(y: y)
                .background(alignment: .bottom) {
                    if y < 0 { DS.Color.bg.frame(height: -y).allowsHitTesting(false) }
                }
                .opacity(motion.opacity)
                .allowsHitTesting(!motion.closing)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) {
            motion.updateHeight($0, reduced: reduced, voiceOver: voiceOver)
        }
        .task(id: motion.flight?.date) {
            guard let flight = motion.flight else { return }
            do { try await Task.sleep(for: .seconds(motion.duration(of: flight))) }
            catch { return }
            motion.finish(flight, onClose: onClose)
        }
    }
}

private struct DSDrawerHostModifier: ViewModifier {
    let clearOn: Bool
    @State private var host = DSDrawerHostState()

    func body(content: Content) -> some View {
        content
            .environment(\.dsDrawerHost, host)
            .overlay {
                if !host.entries.isEmpty {
                    ZStack {
                        ForEach(host.entries) { entry in
                            DSDrawerOverlayView(style: entry.style, motion: entry.motion, content: entry.content,
                                                onFinishClose: entry.finishClose)
                                .id(entry.id)
                        }
                    }
                    .environment(\.dsDrawerHost, host)
                }
            }
            .onChange(of: clearOn) { _, shouldClear in
                if shouldClear { host.clearAll() }
            }
    }
}

private struct DSDrawerBoolPresenter<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let style: DSDrawerStyle
    let onDismiss: (() -> Void)?
    let sheetContent: () -> SheetContent
    @Environment(\.dsDrawerHost) private var host
    @Environment(\.dsReduceMotion) private var dsReduceMotion
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled
    @State private var activeToken: UUID?
    @State private var localMotion: DSDrawerMotion?

    private var reduced: Bool { !animationsEnabled || dsReduceMotion }

    func body(content: Content) -> some View {
        content
            .overlay {
                if host == nil, let motion = localMotion {
                    DSDrawerOverlayView(style: style, motion: motion, content: AnyView(sheetContent())) {
                        localMotion = nil
                        if isPresented { isPresented = false }
                        onDismiss?()
                    }
                }
            }
            .onChange(of: isPresented, initial: true) { _, open in
                sync(open: open)
            }
            .onDisappear {
                if let token = activeToken {
                    activeToken = nil
                    host?.removeImmediately(id: token)
                }
                localMotion = nil
            }
    }

    private func sync(open: Bool) {
        if let host {
            if open {
                guard activeToken == nil else { return }
                let token = UUID()
                activeToken = token
                host.present(id: token, style: style, settled: !animationsEnabled, content: AnyView(sheetContent())) {
                    let wasActive = activeToken == token
                    if wasActive { activeToken = nil }
                    if isPresented { isPresented = false }
                    onDismiss?()
                }
            } else if let token = activeToken {
                activeToken = nil
                host.close(id: token, reduced: reduced)
            }
        } else {
            if open {
                if localMotion == nil { localMotion = DSDrawerMotion(settled: !animationsEnabled) }
            } else if let motion = localMotion {
                motion.close(reduced: reduced) {
                    localMotion = nil
                    onDismiss?()
                }
            }
        }
    }
}

private struct DSDrawerItemPresenter<Item: Identifiable, SheetContent: View>: ViewModifier {
    @Binding var item: Item?
    let style: DSDrawerStyle
    let onDismiss: (() -> Void)?
    let sheetContent: (Item) -> SheetContent
    @Environment(\.dsDrawerHost) private var host
    @Environment(\.dsReduceMotion) private var dsReduceMotion
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled
    @State private var activeToken: UUID?
    @State private var localItem: Item?
    @State private var localMotion: DSDrawerMotion?

    private var reduced: Bool { !animationsEnabled || dsReduceMotion }

    func body(content: Content) -> some View {
        content
            .overlay {
                if host == nil, let localItem, let motion = localMotion {
                    DSDrawerOverlayView(style: style, motion: motion, content: AnyView(sheetContent(localItem))) {
                        self.localItem = nil
                        self.localMotion = nil
                        if item != nil { item = nil }
                        onDismiss?()
                    }
                    .id(localItem.id)
                }
            }
            .onChange(of: item?.id, initial: true) { _, _ in
                sync()
            }
            .onDisappear {
                if let token = activeToken {
                    activeToken = nil
                    host?.removeImmediately(id: token)
                }
                localItem = nil
                localMotion = nil
            }
    }

    private func sync() {
        if let host {
            if let value = item {
                if let old = activeToken {
                    activeToken = nil
                    host.removeImmediately(id: old)
                }
                let token = UUID()
                activeToken = token
                host.present(id: token, style: style, settled: !animationsEnabled, content: AnyView(sheetContent(value))) {
                    let wasActive = activeToken == token
                    if wasActive { activeToken = nil }
                    if item?.id == value.id { item = nil }
                    onDismiss?()
                }
            } else if let token = activeToken {
                activeToken = nil
                host.close(id: token, reduced: reduced)
            }
        } else {
            if let value = item {
                localItem = value
                localMotion = DSDrawerMotion(settled: !animationsEnabled)
            } else if let motion = localMotion {
                motion.close(reduced: reduced) {
                    localItem = nil
                    localMotion = nil
                    onDismiss?()
                }
            }
        }
    }
}

extension View {
    /// Installs the root drawer stack overlay above navigation bars and tab bars (YHU-11 #7 / 5A).
    public func dsDrawerHost(clearOn trigger: Bool = false) -> some View {
        modifier(DSDrawerHostModifier(clearOn: trigger))
    }

    /// Presents a fitted drawer sheet with the unified `DSMotion.smooth` drag physics.
    public func dsSheet<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        modifier(DSDrawerBoolPresenter(isPresented: isPresented, style: .fitted, onDismiss: nil, sheetContent: content))
    }

    /// Presents a drawer sheet (`.fitted` or `.tall`) with the unified `DSMotion.smooth` drag physics.
    public func dsDrawerSheet<Content: View>(isPresented: Binding<Bool>, style: DSDrawerStyle = .fitted,
                                             onDismiss: (() -> Void)? = nil,
                                             @ViewBuilder content: @escaping () -> Content) -> some View {
        modifier(DSDrawerBoolPresenter(isPresented: isPresented, style: style, onDismiss: onDismiss, sheetContent: content))
    }

    /// Presents an item-driven drawer sheet (`.fitted` or `.tall`) with the unified `DSMotion.smooth` drag physics.
    public func dsDrawerSheet<Item: Identifiable, Content: View>(item: Binding<Item?>, style: DSDrawerStyle = .tall,
                                                                 onDismiss: (() -> Void)? = nil,
                                                                 @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        modifier(DSDrawerItemPresenter(item: item, style: style, onDismiss: onDismiss, sheetContent: content))
    }
}
