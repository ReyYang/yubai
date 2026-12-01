import SwiftUI

public struct Toast: View {
    /// `.warning` is the amber bar for a failure that lost nothing: warn colors, a plain text action,
    /// at most two lines, six seconds.
    public enum Tone: Sendable { case neutral, warning }
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var visible = false
    @State private var expanded = false
    /// When this bar ends, fixed the first time it shows in the foreground. Keeps its remaining time across .inactive; entering .background dismisses it at once.
    @State private var endsAt: (text: String, date: Date)?
    @State private var naturalHeight: CGFloat = 0
    @State private var intrinsicWidth: CGFloat = 0
    @State private var availableWidth: CGFloat = 0
    public var text: String
    var undoTitle = "撤销"
    public var onUndo: (() -> Void)? = nil
    public var onDismiss: (() -> Void)? = nil
    public var messageIdentifier = "toastMessage"
    public var undoIdentifier = "undoLastChange"
    /// A bar with its own end time (the 4-second delete bar); entering the background still dismisses it at once.
    public var deadline: Date? = nil
    public var tone: Tone = .neutral
    private var warning: Bool { tone == .warning }
    private var truncated: Bool { !textSize.isAccessibilitySize && availableWidth > 0 && intrinsicWidth > availableWidth + 0.5 }
    private var hasChevron: Bool { !warning && !textSize.isAccessibilitySize && (truncated || expanded) }
    private var scrollsMessage: Bool { expanded || textSize.isAccessibilitySize }
    private var timerKey: String { text + "-\(expanded)-\(visible)-\(phase)-\(voiceOver)" }
    public var body: some View {
        ZStack { if visible { surface } }
            .task(id: text) {
                expanded = false
                endsAt = nil
                if phase == .background { onDismiss?(); return }
                if let deadline, deadline <= Date(), !voiceOver { onDismiss?(); return }
                withAnimation(DSMotion.animation(.popIn, reduceMotion: reduceMotion)) { visible = true }
                #if os(iOS)
                AccessibilityNotification.Announcement(text + (onUndo == nil || warning ? "" : "，可撤销")).post()
                #endif
            }
            .task(id: timerKey) {
                // A bar with its own deadline ends there even when expanded; with VoiceOver on it waits
                // for the next action instead (deviates from the canvas' 4 seconds on purpose).
                guard visible, deadline != nil || !expanded, phase != .background, deadline == nil || !voiceOver else { return }
                #if DEBUG && targetEnvironment(simulator)
                if onUndo != nil && DSUITestHooks.keepsUndoReceipt { return }
                #endif
                let end: Date
                if let deadline { end = deadline }
                else if let endsAt, endsAt.text == text { end = endsAt.date }
                else {
                    // The clock starts once the bar has been seen: not while the app is only coming back.
                    guard phase == .active else { return }
                    end = Date().addingTimeInterval(onUndo == nil && !warning ? Self.plainLifetime : Self.undoLifetime)
                    endsAt = (text, end)
                }
                let wait = end.timeIntervalSinceNow
                if wait > 0 { do { try await Task.sleep(for: .seconds(wait)) } catch { return } }
                guard !Task.isCancelled, deadline != nil || !expanded else { return }
                dismiss()
            }
            .onChange(of: phase) { _, newPhase in
                guard newPhase == .background else { return }
                endsAt = nil
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    visible = false
                    onDismiss?()
                }
            }
    }
    /// Seconds a bar stays: a plain receipt, and one with 撤销.
    public static let plainLifetime: TimeInterval = 4
    public static let undoLifetime: TimeInterval = 6
    private var surface: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: YubaiSpace.space8))
            : AnyLayout(HStackLayout(alignment: expanded ? .top : .center, spacing: YubaiSpace.space8))
        return layout {
            HStack(alignment: expanded ? .top : .center, spacing: YubaiSpace.none) {
                    ScrollView { message }
                        .frame(height: min(max(YubaiSize.tapMin, naturalHeight), scrollsMessage ? YubaiSize.toastExpandedMaximumHeight : .greatestFiniteMagnitude))
                        .scrollBounceBehavior(.basedOnSize).scrollDisabled(!scrollsMessage)
                        .padding(.trailing, hasChevron ? YubaiSpace.space8 : YubaiSpace.none)
                    if hasChevron {
                        Button(action: toggle) {
                            DSIconView(icon: expanded ? .chevronUp : .chevronDown, size: YubaiFont.caption.size)
                                .foregroundStyle(YubaiColor.labelSecondary)
                        }.buttonStyle(TextLinkStyle()).accessibilityIdentifier("expandToast")
                            .accessibilityLabel(expanded ? "关闭提示" : "展开完整提示")
                            .accessibilityValue(expanded ? "已展开" : "")
                            .accessibilityHint("也可以点提示文字或向下划关闭")
                    }
            }.frame(maxWidth: .infinity, minHeight: YubaiSize.tapMin, alignment: .leading)
                .layoutPriority(1)
                .contentShape(Rectangle())
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("toastBody")
            if let onUndo, warning {
                Button(action: onUndo) {
                    Text(undoTitle).dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.warnStrong)
                        .fixedSize().padding(.horizontal, DS.Space.s8).frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.fixedSize().dsPressStyle()
                    .accessibilityIdentifier(undoIdentifier)
            } else if let onUndo {
                Button(action: onUndo) {
                    Text(undoTitle).yubaiFont(YubaiFont.row, weight: .semibold).foregroundStyle(YubaiColor.brandInk)
                        .fixedSize().padding(.horizontal, YubaiSpace.space16).frame(minHeight: YubaiSize.tapMin)
                        .background(YubaiColor.brandTint, in: Capsule()).yubaiHitTarget()
                }.fixedSize().buttonStyle(PressButtonStyle())
                    .accessibilityIdentifier(undoIdentifier)
            }
        }.padding(.leading, YubaiSpace.insetCard).padding(.trailing, YubaiSpace.space8).padding(.vertical, YubaiSpace.space4)
            .frame(maxWidth: .infinity)
            // The unconstrained ruler must not be a descendant of the
            // message's accessible button: SwiftUI unions those bounds even
            // when the ruler is hidden from accessibility.
            .background(alignment: .topLeading) {
                Text(text).yubaiFont(YubaiFont.body).lineLimit(1).fixedSize()
                    .deferredGeometryChange(for: CGFloat.self, of: { $0.size.width }) { intrinsicWidth = $0 }
                    .hidden().accessibilityHidden(true).allowsHitTesting(false)
                    .frame(width: 0, height: 0).clipped()
            }
            .frame(minHeight: YubaiSize.buttonHeight)
            .modifier(ToastSurface(warning: warning))
            .transition(DSMotion.toastTransition(reduceMotion: reduceMotion))
            .simultaneousGesture(DragGesture(minimumDistance: YubaiSpace.gapGroup).onEnded { value in
                if value.translation.height > YubaiSpace.gapSection { dismiss() }
            })
    }
    private var message: some View {
        Button(action: toggle) {
            messageText
                // Only a measured long message may collapse. Short receipts must
                // retain every glyph, including during the first layout pass.
                .lineLimit(warning ? 2 : expanded || textSize.isAccessibilitySize || !truncated ? nil : 1).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true).yubaiTextLineBox(YubaiFont.body)
                .frame(maxWidth: .infinity, minHeight: YubaiSize.tapMin, alignment: .leading)
                .yubaiHitTarget(alignment: .leading)
                .deferredGeometryChange(for: CGSize.self, of: { $0.size }) { size in
                    availableWidth = size.width; naturalHeight = size.height
                }
        }.buttonStyle(.plain)
            .accessibilityLabel(text).accessibilityIdentifier(messageIdentifier)
    }
    @ViewBuilder private var messageText: some View {
        if warning { Text(text).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.warnStrong) }
        else { Text(text).yubaiFont(YubaiFont.body).foregroundStyle(YubaiColor.label) }
    }
    private func toggle() {
        if warning || expanded || !truncated { dismiss() }
        else { withAnimation(DSMotion.animation(.accordion, reduceMotion: reduceMotion)) { expanded = true } }
    }
    private func dismiss() {
        withAnimation(DSMotion.animation(.dismiss, reduceMotion: reduceMotion)) { visible = false; onDismiss?() }
    }
    public init(text: String, undoTitle: String = "撤销", onUndo: (() -> Void)? = nil, onDismiss: (() -> Void)? = nil, messageIdentifier: String = "toastMessage", undoIdentifier: String = "undoLastChange", deadline: Date? = nil, tone: Tone = .neutral) {
        self.tone = tone
        self.text = text
        self.undoTitle = undoTitle
        self.onUndo = onUndo
        self.onDismiss = onDismiss
        self.messageIdentifier = messageIdentifier
        self.undoIdentifier = undoIdentifier
        self.deadline = deadline
    }
}

/// The bar's surface. The amber bar uses design-system tokens (产品问题 · 批次 B3: 圆角 20、float 阴影、左右 16);
/// the neutral bar keeps its current look until it is redrawn.
private struct ToastSurface: ViewModifier {
    let warning: Bool
    func body(content: Content) -> some View {
        if warning {
            content
                .background(DS.Color.warnSoft, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
                .dsShadow(DS.Shadow.float)
                .padding(.horizontal, DS.Space.s16).padding(.bottom, DS.Space.s12)
        } else {
            content
                .background(YubaiColor.raised, in: RoundedRectangle(cornerRadius: YubaiRadius.row, style: .continuous)).yubaiShadow(YubaiShadow.card)
                .padding(.horizontal, YubaiSpace.insetPage).padding(.bottom, YubaiSpace.gapGroup)
        }
    }
}
