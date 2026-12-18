import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

enum EntryCalendarFocus: Hashable {
    case timePill, calendar
}

struct EntrySheetOverlay: View {
    let model: EntrySheetViewModel
    let onClose: () -> Void
    let onReceipt: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var motion: EntrySheetMotion
    @State private var displayedMonth: Date
    /// nil until a drag decides; true once the sheet took it over, false when it stays with the content.
    @State private var dragOwned: Bool?
    /// Goes false however the drag ends, including when the system cancels it without `onEnded`.
    @GestureState private var dragging = false
    @FocusState private var calendarFocus: EntryCalendarFocus?
    /// VoiceOver: the pill a list popped out of, so closing the list goes back to it.
    @AccessibilityFocusState private var pillFocus: EntryDrawer?
    /// VoiceOver: the first item of the open list.
    @AccessibilityFocusState private var listFocus: Bool
    /// VoiceOver: the sheet's first control, once a VoiceOver / Reduce Motion open has settled (M42).
    @AccessibilityFocusState private var firstFocus: Bool
    /// Only the largest type sizes scroll the form; there a drag belongs to the scroll unless it is at the top.
    @State private var formScroll = EntryFormScroll()

    init(model: EntrySheetViewModel, onClose: @escaping () -> Void, onReceipt: @escaping () -> Void = {}) {
        self.model = model
        self.onClose = onClose
        self.onReceipt = onReceipt
        _motion = State(initialValue: EntrySheetMotion(settled: model.settled))
        _displayedMonth = State(initialValue: DSCalendarPopover.initialMonth(for: model.draft.date, now: model.now))
    }

    var body: some View {
        GeometryReader { geo in
            let bottom = geo.safeAreaInsets.bottom
            let maxHeight = geo.size.height + bottom
            ZStack(alignment: .bottom) {
                EntryScrimView(motion: motion, color: DS.Color.scrim, close: cancel)
                    .ignoresSafeArea()
                if model.categoryOnly {
                    EntryCategoryPanelView(model: model, safeBottom: bottom, maxHeight: maxHeight, confirm: save, titleFocus: $firstFocus)
                        .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: onClose, fill: DS.Color.bg))
                } else {
                    EntrySheetView(model: model, safeBottom: bottom, maxHeight: maxHeight,
                                   calendarFocus: $calendarFocus, pillFocus: $pillFocus, firstFocus: $firstFocus, formScroll: $formScroll,
                                   save: save, receipt: onReceipt)
                        // Once the sheet owns the drag, the key under the finger lets go and the form stops scrolling.
                        // Applied outside the sheet's body, so only the controls see it; the drag below stays live.
                        .disabled(dragOwned == true)
                        // Spec-Gestures: alongside the keys and the scroll. The sheet decides by direction first.
                        // Always `.all`: switching the mask when a list closes rebuilds the gesture and swallows
                        // the next tap. `sheetDrag` already declines while a list is open.
                        .simultaneousGesture(sheetDrag, including: .all)
                        .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: onClose))
                        .accessibilityHidden(model.categoryPanel || model.drawer?.isPopover == true || model.viewingPhoto)
                }
                if model.categoryPanel && !model.categoryOnly {
                    EntryCategoryPanelDrawer(model: model, safeBottom: bottom, maxHeight: maxHeight,
                                             close: { model.dismissCategoryPanel() })
                }
                if model.viewingPhoto, let photo = model.receiptPhoto {
                    ReceiptPhotoView(photo: photo, close: { model.viewingPhoto = false })
                        .transition((reduced ? AnyTransition.opacity : .move(edge: .trailing)).passingTouchesWhenLeaving.animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity)))
                        .zIndex(2)
                }
                if model.managingCategories {
                    EntryCategoryManagerView(model: model, close: { model.managingCategories = false })
                        .transition((reduced ? AnyTransition.opacity : .move(edge: .trailing)).passingTouchesWhenLeaving.animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity)))
                        .zIndex(1)
                }
            }
            .overlayPreferenceValue(EntryPillAnchors.self) { frames in
                if let drawer = model.drawer, drawer.isPopover, let anchor = frames.drawn[drawer.anchor] {
                    popover(drawer, anchor: anchor, pills: frames.hit, drawn: frames.drawn)
                        // Reduce Motion: switching lists replaces the content with a fade; position and width land at once.
                        .id(reduced ? drawer : nil)
                        // The whole-screen catcher stops taking taps as the list starts to fade (产品审计 4).
                        .transition(AnyTransition.opacity.passingTouchesWhenLeaving.animation(DSMotion.animation(.menu, reduceMotion: reduced, property: .opacity)))
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .accessibilityElement(children: .contain)
            .animation(DSMotion.animation(.menu, reduceMotion: reduced), value: model.drawer?.isPopover == true ? model.drawer : nil)
            .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: model.categoryPanel)
            .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: model.managingCategories)
        }
        .accessibilityAction(.escape) { closeTopLayer() }
        .onChange(of: dragging) { _, active in
            guard !active else { return }
            // Cleared here, after the touch is fully over, so the key under the finger stays disabled through its release.
            dragOwned = nil
            motion.settleIfDragging(reduced: reduced)
        }
        .onAppear { model.leaving = false }
        .onChange(of: motion.settledForVoiceOver) { _, settled in
            // Only onto this sheet as it is: not while it leaves, nor under a list, panel or manager on top of it.
            guard settled, !motion.closing, model.drawer == nil, !model.managingCategories,
                  !model.categoryPanel || model.categoryOnly else { return }
            firstFocus = true
        }
        .onChange(of: motion.closing) { _, closing in model.leaving = closing }
        .onChange(of: model.drawer == .calendar) { wasOpen, isOpen in
            if wasOpen && !isOpen { calendarFocus = .timePill }
        }
        .onChange(of: model.drawer) { old, new in
            // 更多 → 截图 closes the list as the photo opens; focus goes to the photo, and back to 更多 after it.
            guard let old, old.isPopover, new?.isPopover != true, !model.viewingPhoto else { return }
            pillFocus = old
        }
        .onChange(of: model.viewingPhoto) { wasOpen, isOpen in
            if wasOpen && !isOpen { pillFocus = .more }
        }
        .onAppear { model.schedulePreview() }
        .onChange(of: model.draft) { _, _ in model.schedulePreview() }
        .onChange(of: model.ledger.updatedAt) { _, _ in model.schedulePreview() }
        .onDisappear { model.cancelPreview() }
        .alert("这笔没有记下", isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })) {
            Button("好") { model.failure = nil }
        } message: {
            Text(model.failure ?? "")
        }
        // YHU-34: 记下 asks what only the person knows. Every button settles the question itself; the save runs once
        // this alert has gone, so a second question (还完多出 → 已算在余额里) can show in its place.
        .alert(model.saveQuestion?.title ?? "", isPresented: Binding(get: { model.saveQuestion != nil }, set: { _ in }),
               presenting: model.saveQuestion) { question in
            switch question {
            case .overpayment:
                Button("照样记下") { model.answer(question); saveAfterQuestion() }
                Button("改一下", role: .cancel) { model.dismissSaveQuestion() }
            case .reconciled:
                Button("已算在余额里") { model.answer(question, heldInBalance: true); saveAfterQuestion() }
                Button("核对后新发生的") { model.answer(question, heldInBalance: false); saveAfterQuestion() }
                Button("取消", role: .cancel) { model.dismissSaveQuestion() }
            }
        } message: { question in
            Text(question.message)
        }
    }

    /// Spec-Gestures: one layer closes at a time — the list, then the panel, then the sheet.
    private func closeTopLayer() {
        if model.viewingPhoto { model.viewingPhoto = false }
        else if model.managingCategories { model.managingCategories = false }
        else if model.drawer?.isPopover == true { model.drawer = nil }
        else if model.categoryPanel && !model.categoryOnly { model.dismissCategoryPanel() }
        else { cancel() }
    }

    /// Spec-Gestures 记一笔 · 下拉收起: anywhere on the sheet, once it moves more down than across.
    /// The first 6 pt decide: across stays with the content; up or down takes the sheet, except in the
    /// scrolling form (largest type), where up, or down while not at the top, stays with the scroll.
    private var sheetDrag: some Gesture {
        DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                if dragOwned == nil {
                    let vertical = abs(value.translation.height) > abs(value.translation.width)
                    let down = value.translation.height > 0
                    let scrollKeeps = formScroll.scrolls && (!down || !formScroll.atTop)
                    dragOwned = vertical && !scrollKeeps && model.drawer == nil && !model.categoryPanel
                }
                if dragOwned == true { motion.drag(value) }
            }
            .onEnded { value in
                guard dragOwned == true else { return }
                if motion.willDismiss(value) { model.retainDraft() }
                motion.release(value, reduced: reduced, onClose: onClose)
            }
    }

    /// Spec-Gestures 一次关一层: pulling down on a list's or panel's backdrop closes that layer only.
    private func closeDrag(_ close: @escaping () -> Void) -> some Gesture {
        DragGesture(minimumDistance: EntrySpec.dragMinimum).onEnded { value in
            if value.translation.height > abs(value.translation.width) { close() }
        }
    }

    @ViewBuilder private func popover(_ drawer: EntryDrawer, anchor: Anchor<CGRect>,
                                      pills: [EntryDrawer: Anchor<CGRect>], drawn: [EntryDrawer: Anchor<CGRect>]) -> some View {
        GeometryReader { geometry in
            let pill = geometry[anchor]
            let targets = pills.mapValues { geometry[$0] }
            let shapes = drawn.mapValues { geometry[$0] }
            // Spec-Type 弹出列表: at accessibility sizes the list takes the screen width less 16 a side.
            let width = typeSize.isAccessibilitySize ? geometry.size.width - DS.Space.s16 * 2
                : min(popoverWidth(drawer), geometry.size.width - DS.Space.s20 * 2)
            // Lists rise above their pill.
            let available = max(0, pill.minY - EntrySpec.popoverGap)
            let margin = typeSize.isAccessibilitySize ? DS.Space.s16 : DS.Space.s20
            let leading = min(max(margin, pill.midX - width * EntrySpec.midpoint),
                              geometry.size.width - margin - width)
            ZStack(alignment: .topLeading) {
                // A tap on another pill switches straight to its list; anywhere else closes this one.
                // It covers the safe areas too: a tap up by the status bar closes this list, not the whole sheet.
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .named(EntrySpec.popoverSpace)) { location in
                        // Another pill opens at once; this one, or anywhere else, closes the list.
                        // Where two 44 pt targets overlap, the one drawn under the finger wins; between them, this list closes.
                        let hits = targets.filter { $0.value.contains(location) }.map(\.key)
                        let hit = hits.first { shapes[$0]?.contains(location) == true }
                            ?? (hits.contains(drawer) ? drawer : hits.first)
                        model.drawer = hit == drawer ? nil : hit
                    }
                    .gesture(closeDrag { model.drawer = nil })
                    .accessibilityHidden(true)
                    .ignoresSafeArea()
                ViewThatFits(in: .vertical) {
                    // Pulling down from a day or an account row closes the list too; the scrolling
                    // version (largest type) keeps the drag for its scroll.
                    popoverContent(drawer).simultaneousGesture(closeDrag { model.drawer = nil })
                    ScrollView { popoverContent(drawer) }.scrollIndicators(.hidden)
                }
                .frame(width: width, height: available, alignment: .bottom)
                .offset(x: leading)
                .transition((reduced ? AnyTransition.opacity : .scale(scale: EntrySpec.popoverScale, anchor: .bottom).combined(with: .opacity))
                    .animation(DSMotion.animation(.menu, reduceMotion: reduced, property: .opacity)))
                .focusable()
                .focusEffectDisabled()
                .focused($calendarFocus, equals: .calendar)
                .onKeyPress(.escape) {
                    model.drawer = nil
                    return .handled
                }
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { model.drawer = nil }
            }
        }
        .coordinateSpace(.named(EntrySpec.popoverSpace))
        // Per list, not per appearance: switching straight from one pill to another reuses this view.
        .task(id: drawer) {
            if drawer == .calendar { displayedMonth = DSCalendarPopover.initialMonth(for: model.draft.date, now: model.now) }
            calendarFocus = .calendar
            listFocus = true
        }
    }

    private func popoverWidth(_ drawer: EntryDrawer) -> CGFloat {
        switch drawer {
        case .calendar: EntrySpec.calendarWidth
        case .more: DS.Size.menuW
        case .lend: EntrySpec.lendListWidth
        default: EntrySpec.accountListWidth
        }
    }

    @ViewBuilder private func popoverContent(_ drawer: EntryDrawer) -> some View {
        switch drawer {
        case .calendar:
            DSCalendarPopover(date: model.draft.date, now: model.now, displayedMonth: $displayedMonth,
                              repeats: model.draft.repeatMonthly,
                              canRepeat: model.canRepeat && model.draft.exception == nil,
                              onSelect: model.setDate, onRepeat: model.toggleRepeat, titleFocus: $listFocus)
        case .source, .destination:
            EntryAccountList(model: model, destination: drawer == .destination, firstFocus: $listFocus)
        case .more:
            EntryMoreList(model: model, firstFocus: $listFocus)
        case .lend:
            EntryLendList(model: model, firstFocus: $listFocus)
        default:
            EmptyView()
        }
    }

    private func cancel() {
        guard !motion.closing else { return }
        model.retainDraft()
        motion.close(reduced: reduced, onClose: onClose)
    }

    private func save() {
        guard !motion.closing, model.save() else { return }
        motion.close(reduced: reduced, sealed: true, onClose: onClose)
    }

    private func saveAfterQuestion() {
        Task { @MainActor in save() }
    }
}

/// Wraps 全部分类 (`EntryCategoryPanelView`) with the same `EntrySheetMotion` 1:1 drawer physics as 记一笔 (YHU-11 #7 / 5A).
private struct EntryCategoryPanelDrawer: View {
    let model: EntrySheetViewModel
    let safeBottom: CGFloat
    let maxHeight: CGFloat
    let close: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @State private var motion = EntrySheetMotion(settled: false)
    @State private var panelScroll = EntryFormScroll()
    @State private var dragOwned: Bool?
    @GestureState private var dragging = false

    var body: some View {
        ZStack(alignment: .bottom) {
            EntryScrimView(motion: motion, color: DS.Color.scrim, close: dismissDrawer)
                .ignoresSafeArea()
            EntryCategoryPanelView(model: model, safeBottom: safeBottom, maxHeight: maxHeight, onScrollChange: { panelScroll = $0 })
                .disabled(dragOwned == true)
                .simultaneousGesture(
                    DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                        .updating($dragging) { _, state, _ in state = true }
                        .onChanged { value in
                            if dragOwned == nil {
                                let vertical = abs(value.translation.height) > abs(value.translation.width)
                                let down = value.translation.height > 0
                                let scrollKeeps = panelScroll.scrolls && (!down || !panelScroll.atTop)
                                dragOwned = vertical && !scrollKeeps
                            }
                            if dragOwned == true { motion.drag(value) }
                        }
                        .onEnded { value in
                            guard dragOwned == true else { return }
                            motion.release(value, reduced: reduced, onClose: close)
                        },
                    including: .all
                )
                .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: close, fill: DS.Color.bg))
        }
        .onChange(of: dragging) { _, active in
            guard !active else { return }
            dragOwned = nil
            motion.settleIfDragging(reduced: reduced)
        }
        .accessibilityAction(.escape, dismissDrawer)
    }

    private func dismissDrawer() {
        motion.close(reduced: reduced, onClose: close)
    }
}

/// Whether the form is in its scrolling fallback (largest type) and scrolled to the top.
struct EntryFormScroll: Equatable {
    var scrolls = false
    var atTop = true
}

private struct EntryFormScrollTop: ViewModifier {
    @Binding var formScroll: EntryFormScroll

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top <= 1 } action: { _, top in
                formScroll.atTop = top
            }
        } else {
            // The Mac test build cannot read the offset: never claim the top, so a drag always stays with the scroll.
            content.onAppear { formScroll.atTop = false }
        }
    }
}

/// Where each pill is drawn (its list pops out right above it) and where it takes a tap
/// (the 44 pt target, so a tap on the backdrop can switch straight to it).
struct EntryPillFrames {
    var drawn: [EntryDrawer: Anchor<CGRect>] = [:]
    var hit: [EntryDrawer: Anchor<CGRect>] = [:]
}

private struct EntryPillAnchors: PreferenceKey {
    static var defaultValue: EntryPillFrames { EntryPillFrames() }
    static func reduce(value: inout EntryPillFrames, nextValue: () -> EntryPillFrames) {
        let next = nextValue()
        value.drawn.merge(next.drawn) { $1 }
        value.hit.merge(next.hit) { $1 }
    }
}

private extension View {
    /// Merged into what the subtree already reported: a plain `anchorPreference` would replace it,
    /// and the hit frame set outside a pill would erase the drawn frame set inside it.
    func entryAnchor(_ drawer: EntryDrawer) -> some View {
        transformAnchorPreference(key: EntryPillAnchors.self, value: .bounds) { $0.drawn[drawer] = $1 }
    }

    /// After the 44 pt frame: the whole target counts as the pill for the backdrop's switch.
    func entryHit(_ drawer: EntryDrawer) -> some View {
        transformAnchorPreference(key: EntryPillAnchors.self, value: .bounds) { $0.hit[drawer] = $1 }
    }
}

/// Spec-Motion 没分类按记下 / 金额 0 按记下: the row says where the problem is.
struct EntryShake: ViewModifier {
    let trigger: Int
    @Environment(\.dsReduceMotion) private var reduced

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: CGFloat.zero, trigger: trigger) { view, x in
                view.offset(x: reduced ? .zero : x)
            } keyframes: { _ in
                SpringKeyframe(EntrySpec.shakeOffsets[0], duration: EntrySpec.shakeTimes[0], spring: DSMotion.standard)
                SpringKeyframe(EntrySpec.shakeOffsets[1], duration: EntrySpec.shakeTimes[1], spring: DSMotion.standard)
                SpringKeyframe(EntrySpec.shakeOffsets[2], duration: EntrySpec.shakeTimes[2], spring: DSMotion.standard)
                SpringKeyframe(EntrySpec.shakeOffsets[3], duration: EntrySpec.shakeTimes[3], spring: DSMotion.standard)
                SpringKeyframe(EntrySpec.shakeOffsets[4], duration: EntrySpec.shakeTimes[4], spring: DSMotion.standard)
                SpringKeyframe(EntrySpec.shakeOffsets[5], duration: EntrySpec.shakeTimes[5], spring: DSMotion.standard)
            }
            .sensoryFeedback(.warning, trigger: trigger)
    }
}

struct EntrySheetView: View {
    let model: EntrySheetViewModel
    let safeBottom: CGFloat
    let maxHeight: CGFloat
    let calendarFocus: FocusState<EntryCalendarFocus?>.Binding
    let pillFocus: AccessibilityFocusState<EntryDrawer?>.Binding
    let firstFocus: AccessibilityFocusState<Bool>.Binding
    @Binding var formScroll: EntryFormScroll
    let save: () -> Void
    let receipt: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize

    private var prefersDirectLayout: Bool {
        !typeSize.isAccessibilitySize && !model.hidesKeypad && model.drawer != .split
            && model.draft.exception != .split && !model.hasReceipt && maxHeight >= EntrySpec.compactSheetHeight
    }

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.sheetBody)
        Group {
            if prefersDirectLayout {
                VStack(spacing: .zero) {
                    form
                    footer
                }
            } else {
                ViewThatFits(in: .vertical) {
                    VStack(spacing: .zero) {
                        form
                        footer
                    }
                    VStack(spacing: .zero) {
                        ScrollView { form }
                            .scrollBounceBehavior(.basedOnSize)
                            .scrollIndicators(.hidden)
                            .scrollDismissesKeyboard(.interactively)
                            .modifier(EntryFormScrollTop(formScroll: $formScroll))
                            .onAppear { formScroll.scrolls = true }
                            .onDisappear { formScroll = EntryFormScroll() }
                        footer
                    }
                    .frame(maxHeight: maxHeight)
                }
            }
        }
        .clipShape(EntrySheetShape.top)
        .background { EntrySheetShape.paper }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: model.draft.tab)
        .animation(DSMotion.animation(.accordion, reduceMotion: reduced), value: model.drawer == .purpose)
        .animation(DSMotion.animation(.accordion, reduceMotion: reduced), value: model.drawer == .subcategory)
        .animation(DSMotion.animation(.accordion, reduceMotion: reduced), value: model.drawer == .split)
        .animation(DSMotion.animation(.accordion, reduceMotion: reduced), value: model.subcategories)
        .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: model.draft.exception == .split)
        .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: model.draft.lendTo == nil)
        .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: model.draft.expression.isExpression)
    }

    private var form: some View {
        VStack(spacing: .zero) {
            EntryTopHeaderView(model: model, firstFocus: firstFocus)
            EntryAmountBlockView(model: model)
                .padding(.top, EntrySpec.amountTop)
                .padding(.horizontal, DS.Space.s20)
            typeBody
            EntryPillsRowView(model: model, calendarFocus: calendarFocus, pillFocus: pillFocus)
                .padding(.top, EntrySpec.pillsTop)
                .padding(.horizontal, DS.Space.s20)
            EntryEffectLineView(model: model)
                .padding(.horizontal, DS.Space.s20)
            if model.editingID != nil {
                EntryBalanceLineView(model: model)
                    .padding(.horizontal, DS.Space.s20)
            }
            if model.draft.exception == .split {
                EntryAACardView(model: model)
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.bottom, DS.Space.s8)
            }
            if model.drawer == .split {
                EntryExpandedPanelView(model: model)
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.bottom, DS.Space.s8)
            }
            if model.hasReceipt {
                EntryPill(title: "截图", icon: .screenshot, hint: "查看原始截图", action: receipt)
            }
        }
        .padding(.bottom, EntrySpec.aboveTray)
    }

    @ViewBuilder private var footer: some View {
        if model.hidesKeypad {
            // The keyboard is the bottom edge now; `safeBottom` already counts it.
            EmptyView()
        } else {
            EntryKeypadTrayView(model: model, safeBottom: safeBottom, save: save)
        }
    }

    @ViewBuilder private var typeBody: some View {
        if model.draft.isRoute {
            VStack(spacing: DS.Space.s12) {
                EntryTransferRouteView(model: model, pillFocus: pillFocus)
                if let direction = model.investmentDirection {
                    EntryInvestmentSideView(model: model, direction: direction)
                        .transition(.opacity.animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity)))
                }
            }
            .padding(.top, EntrySpec.routeTop)
            .padding(.horizontal, DS.Space.s20)
        } else {
            // Canvas Q-Lend: a lend takes no category; the row keeps its place so nothing below jumps.
            VStack(spacing: .zero) {
                EntryCategoryRowView(model: model)
                    .padding(.top, EntrySpec.categoryTop)
                    .padding(.horizontal, EntrySpec.categoryInset)
                if model.draft.lendTo == nil && !model.subcategories.isEmpty {
                    EntrySubcategoryStripView(model: model)
                        .padding(.top, EntrySpec.subcatStripTop)
                        .transition(.opacity.animation(DSMotion.animation(.accordion, reduceMotion: reduced, property: .opacity)))
                }
            }
            .opacity(model.draft.lendTo == nil ? 1 : 0)
            .allowsHitTesting(model.draft.lendTo == nil)
            .accessibilityHidden(model.draft.lendTo != nil)
        }
    }
}

struct EntryGrabber: View {
    var body: some View {
        Capsule(style: .continuous).fill(DS.Color.grabber)
            .frame(width: EntrySpec.grabberWidth, height: EntrySpec.grabberHeight)
            .padding(.top, DS.Space.s8)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

/// Spec-Redlines 类型标签: 支出 / 收入 / 转账, three 64 pt columns and a 16 × 3 underline.
struct EntryTopHeaderView: View {
    static let tabs: [EntryType] = [.expense, .income, .transfer]
    let model: EntrySheetViewModel
    /// VoiceOver: lands on the selected type, the sheet's first control (M42).
    var firstFocus: AccessibilityFocusState<Bool>.Binding? = nil
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: .zero) {
            EntryGrabber()
            tabs.frame(minHeight: DS.Size.tapMin)
        }
    }

    private var tabs: some View {
        HStack(spacing: .zero) {
            ForEach(Self.tabs) { type in
                let selected = model.draft.tab == type
                Button {
                    withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity)) { model.select(type) }
                } label: {
                    Text(type.title).dsText(DS.Font.tBody)
                        .fontWeight(selected ? .semibold : .regular)
                        .foregroundStyle(selected ? DS.Color.ink : DS.Color.ink3)
                        .lineLimit(1)
                        .minimumScaleFactor(EntrySpec.amountMinimumScale)
                        .frame(minWidth: EntrySpec.tabColumn, minHeight: DS.Size.tapMin)
                }
                .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                // An adjustment keeps its type (YHU-34): the other tabs do nothing, so they take no tap.
                .disabled(model.locksType && !selected)
                .opacity(model.locksType && !selected ? RedrawSpec.disabledOpacity : 1)
                .accessibilityHint("切换到\(type.title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("entryNature_" + type.rawValue)
                .modifier(OptionalAccessibilityFocus(binding: selected ? firstFocus : nil))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .overlay(alignment: .bottomLeading) {
            GeometryReader { geo in
                let width = geo.size.width / CGFloat(Self.tabs.count)
                let index = Self.tabs.firstIndex(of: model.draft.tab) ?? 0
                Capsule(style: .continuous).fill(DS.Color.ink)
                    .frame(width: EntrySpec.thumbWidth, height: EntrySpec.thumbHeight)
                    .offset(x: width * (CGFloat(index) + EntrySpec.midpoint) - EntrySpec.thumbWidth * EntrySpec.midpoint)
                    .animation(DSMotion.animation(.control, reduceMotion: reduced), value: index)
            }
            .frame(height: EntrySpec.thumbHeight)
            .padding(.bottom, EntrySpec.thumbInset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("记账类型")
    }
}

/// Spec-Redlines 金额行 + 用途.
private struct EntryAmountBlockView: View {
    @Bindable var model: EntrySheetViewModel
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.amountBlock)
        VStack(spacing: .zero) {
            HStack(spacing: DS.Space.s8) {
                Text(amountText)
                    .dsText(DS.Font.nEntry)
                    .foregroundStyle(amountColor)
                    .lineLimit(1)
                    .minimumScaleFactor(EntrySpec.amountMinimumScale)
                    .contentTransition(reduced ? .identity : .numericText())
                    .animation(DSMotion.animation(.number, reduceMotion: reduced), value: model.money)
                    .accessibilityLabel("金额")
                    .accessibilityValue(model.draft.expression.formattedDisplay)
                    .accessibilityHint("用下方键盘输入")
                    .accessibilityIdentifier("entryKeypadAmount")
                EntryAmountCaretView(steady: model.settled || model.drawer == .purpose)
            }
            .frame(minHeight: EntrySpec.amountRow)
            .modifier(EntryShake(trigger: model.amountPulse))
            if model.draft.expression.isExpression {
                Text(model.draft.expression.formattedDisplay + " = " + Money.text(model.money, currency: false))
                    .dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
                    .lineLimit(1).minimumScaleFactor(EntrySpec.amountMinimumScale)
                    .frame(minHeight: DS.Space.s20)
                    .transition(.opacity)
            }
            purpose
            if let note = model.sourceNote {
                Text(note).dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                    .lineLimit(2).multilineTextAlignment(.center)
                    .padding(.horizontal, DS.Space.s16)
                    .accessibilityLabel("原备注，" + note)
                    .accessibilityIdentifier("entrySourceNote")
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var purpose: some View {
        if model.drawer == .purpose {
            DSInlineTextField(title: "用途", text: $model.draft.purpose, icon: .edit) { model.drawer = nil }
                .submitLabel(.done)
                .accessibilityIdentifier("entryPurpose")
        } else {
            Button { model.toggleDrawer(.purpose) } label: {
                HStack(spacing: EntrySpec.gap) {
                    DS.Icon.edit.view(size: EntrySpec.purposeIcon, color: DS.Color.ink3)
                    Text(model.draft.purpose.isEmpty ? "用途" : model.draft.purpose)
                        .dsText(DS.Font.tBody)
                        .foregroundStyle(model.draft.purpose.isEmpty ? DS.Color.ink3 : DS.Color.ink2)
                        .lineLimit(1)
                }
                .frame(minHeight: EntrySpec.purposeHeight)
                .padding(.horizontal, DS.Space.s8)
            }
            .buttonStyle(EntryTactileButtonStyle())
            .frame(minHeight: EntrySpec.purposeHeight)
            .accessibilityLabel("用途")
            .accessibilityValue(model.draft.purpose)
            .accessibilityHint("填写这笔账的用途")
            .accessibilityIdentifier("entryPurpose")
        }
    }

    private var amountText: String {
        let expression = model.draft.expression
        if expression.isExpression { return Money.text(model.money, currency: false) }
        return expression.isEmpty ? "0.00" : expression.formattedDisplay
    }

    private var amountColor: Color {
        if model.draft.expression.isEmpty { return DS.Color.chevron }
        if model.reserveShortageForInvestment { return DS.Color.warnInk }
        return model.draft.type == .income ? DS.Color.accentInk : DS.Color.ink
    }
}

private struct EntryAmountCaretView: View {
    let steady: Bool
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.caret)
        Group {
            if steady || reduced {
                bar
            } else {
                TimelineView(.periodic(from: .now, by: EntrySpec.caretHalfPeriod)) { context in
                    let phase = Int(context.date.timeIntervalSinceReferenceDate / EntrySpec.caretHalfPeriod)
                    bar.opacity(phase.isMultiple(of: 2) ? 1 : 0)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var bar: some View {
        Capsule(style: .continuous).fill(DS.Color.accent)
            .frame(width: EntrySpec.caretWidth, height: EntrySpec.caretHeight)
    }
}

/// Spec-Redlines 分类行: five equal columns — four recent categories and 全部.
private struct EntryCategoryRowView: View {
    let model: EntrySheetViewModel
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.categoryRow)
        let ring = model.needsCategory && model.draft.category == nil
        HStack(alignment: .top, spacing: .zero) {
            ForEach(model.topCategories) { category in
                let selected = category.name == model.draft.category
                let hint = selected && !category.subcategories.isEmpty
                    ? "下方有 \(category.subcategories.count) 个小类"
                    : "选择分类"
                EntryCategoryCircle(name: selected ? model.draft.subcategory ?? category.name : category.name,
                                    icon: category.entryIcon, selected: selected, ring: ring,
                                    suggested: model.draft.category == nil && model.shownSuggestion?.category == category.name,
                                    hint: hint) {
                    EntryRenderDiagnostics.event("categoryTap")
                    withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) {
                        model.toggle(category: category.name)
                    }
                }
                .accessibilityIdentifier("entryCategory_" + category.name)
            }
            EntryCategoryCircle(name: "全部", icon: .catAll, ring: ring, hint: "展开全部分类") { model.openCategoryPanel() }
                .accessibilityIdentifier("entryCategoryMore")
        }
        .modifier(EntryShake(trigger: model.categoryPulse))
        .animation(DSMotion.animation(.stateChange, reduceMotion: reduced), value: ring)
        .accessibilityElement(children: .contain)
        .accessibilityValue(ring ? "先选分类" : "")
    }
}

/// YHU-8 4A: horizontal subcategory chip strip directly below the category circles.
private struct EntrySubcategoryStripView: View {
    let model: EntrySheetViewModel
    @Environment(\.dsReduceMotion) private var reduced
    @State private var newSubName = ""

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.subRow)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Space.s8) {
                ForEach(model.subcategories, id: \.self) { sub in
                    let selected = model.draft.subcategory == sub
                    Button {
                        withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity)) {
                            model.toggle(subcategory: sub)
                        }
                    } label: {
                        Text(sub).dsText(DS.Font.tPill)
                            .fontWeight(selected ? .semibold : .regular)
                            .foregroundStyle(selected ? DS.Color.accentInk : DS.Color.ink2)
                            .lineLimit(1)
                            .padding(.horizontal, DS.Space.s12)
                            .frame(minHeight: DS.Size.chipH)
                            .dsPill(selected ? DS.Color.accentSoft : DS.Color.surface)
                            .frame(minHeight: DS.Size.tapMin)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("entrySubcategory_" + sub)
                }
                if model.drawer == .subcategory {
                    DSInlineTextField(title: "新小类", text: $newSubName, autoFocus: true, embedded: true, font: DS.Font.tPill) {
                        commitNewSub()
                    }
                    .submitLabel(.done)
                    .frame(minWidth: EntrySpec.subcatAddFieldWidth)
                    .padding(.horizontal, DS.Space.s12)
                    .frame(height: DS.Size.chipH)
                    .dsPill(DS.Color.surface)
                    .frame(minHeight: DS.Size.tapMin)
                    .accessibilityIdentifier("entrySubcategoryNewField")
                } else {
                    Button {
                        newSubName = ""
                        model.drawer = .subcategory
                    } label: {
                        DS.Icon.add.view(size: EntrySpec.flagClearIcon, color: DS.Color.accentInk)
                            .frame(width: DS.Size.chipH, height: DS.Size.chipH)
                            .dsPill(DS.Color.surface)
                            .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                    .accessibilityLabel("添加小类")
                    .accessibilityIdentifier("entrySubcategoryAdd")
                }
            }
            .padding(.horizontal, DS.Space.s20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("entrySubcategoryStrip")
    }

    private func commitNewSub() {
        let cleaned = newSubName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty { _ = model.addSubcategory(cleaned) }
        newSubName = ""
        model.drawer = nil
    }
}

/// One category circle: 记一笔's row and panel, and 整理分类's grid.
struct EntryCategoryCircle: View {
    @Environment(\.dsReduceMotion) private var reduced
    let name: String
    let icon: DS.Icon
    var selected = false
    var ring = false
    var suggested = false
    var hint = "选择分类"
    /// 整理分类 names its pick in ink (canvas C1-Triage); 记一笔 in accent.
    var selectedNameColor = DS.Color.accentInk
    /// 整理分类 reads the whole state in one label: 「餐饮，猜的，已选」.
    var spokenLabel: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: EntrySpec.gap) {
                icon.view(size: EntrySpec.categoryIcon, color: selected ? DS.Color.accentInk : DS.Color.ink2)
                    .frame(width: DS.Size.catCircle, height: DS.Size.catCircle)
                    .dsPill(selected ? DS.Color.accentSoft : DS.Color.surface)
                    .overlay {
                        if ring {
                            Circle().strokeBorder(DS.Color.warn, lineWidth: DS.Stroke.focus)
                                .transition(.opacity.animation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity)))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if suggested && !selected {
                            Circle().fill(DS.Color.accent)
                                .frame(width: DS.Space.s8, height: DS.Space.s8)
                                .padding(EntrySpec.guessRing)
                                .background(DS.Color.bg, in: Circle())
                                .padding(max(0, EntrySpec.guessInset - EntrySpec.guessRing))
                        }
                    }
                Text(name).dsText(DS.Font.tCaption)
                    .foregroundStyle(selected ? selectedNameColor : DS.Color.ink2)
                    .fontWeight(selected ? .semibold : .regular)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(EntrySpec.amountMinimumScale)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
        .frame(maxWidth: .infinity)
        .accessibilityLabel(spokenLabel ?? name)
        .accessibilityValue(spokenLabel == nil && suggested && !selected ? "建议" : "")
        .accessibilityHint(hint)
        .accessibilityAddTraits(spokenLabel == nil && selected ? .isSelected : [])
    }
}

/// Main.dc.html 从 / 到: two cards; 到 a savings account makes it 存入.
private struct EntryTransferRouteView: View {
    let model: EntrySheetViewModel
    let pillFocus: AccessibilityFocusState<EntryDrawer?>.Binding

    var body: some View {
        HStack(spacing: DS.Space.s8) {
            card(destination: false)
            DS.Icon.arrowRight.view(size: EntrySpec.routeArrow, color: DS.Color.ink3)
                .frame(width: EntrySpec.routeArrowColumn)
                .accessibilityHidden(true)
            card(destination: true)
        }
    }

    private func card(destination: Bool) -> some View {
        let drawer: EntryDrawer = destination ? .destination : .source
        let account = model.account(destination ? model.draft.destinationID : model.draft.accountID)
        let title = account?.name ?? (destination ? "转入账户" : "转出账户")
        return Button { model.toggleDrawer(drawer) } label: {
            VStack(alignment: .leading, spacing: .zero) {
                Text(destination ? "到" : "从").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                HStack(spacing: EntrySpec.gap) {
                    (account?.kind.icon ?? .acctWallet).view(size: EntrySpec.pillIcon, color: DS.Color.ink2)
                    Text(title).dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.ink)
                        .lineLimit(1).minimumScaleFactor(EntrySpec.amountMinimumScale)
                }
            }
            .padding(.horizontal, EntrySpec.pillInset)
            .frame(maxWidth: .infinity, minHeight: EntrySpec.routeCard, alignment: .leading)
            .background(model.drawer == drawer ? DS.Color.selected : DS.Color.surface,
                        in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .entryAnchor(drawer)
        }
        .buttonStyle(EntryTactileButtonStyle())
        .entryHit(drawer)
        .accessibilityFocused(pillFocus, equals: drawer)
        .accessibilityLabel((destination ? "到，" : "从，") + title)
        .accessibilityHint(destination ? "选择转入账户" : "选择转出账户")
    }
}

private struct EntryAACardView: View {
    let model: EntrySheetViewModel
    private var names: [String] { model.fixtureSplitNames.isEmpty ? ["我", "TA"] : model.fixtureSplitNames }

    var body: some View {
        Button { model.toggleDrawer(.split) } label: {
            HStack(spacing: EntrySpec.compactPadding) {
                HStack(spacing: EntrySpec.avatarOverlap) {
                    ForEach(names, id: \.self) { name in
                        let mine = name == "我"
                        Text(name).dsText(DS.Font.tCaption).fontWeight(.semibold)
                            .foregroundStyle(mine ? DS.Color.accentInk : DS.Color.ink2)
                            .frame(width: EntrySpec.avatarSize, height: EntrySpec.avatarSize)
                            .background(mine ? DS.Color.accentSoft : DS.Color.raised, in: Circle())
                            .overlay { Circle().strokeBorder(DS.Color.surface, lineWidth: EntrySpec.avatarBorder) }
                    }
                }
                .accessibilityHidden(true)
                Spacer(minLength: .zero)
                Text("我承担").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                Text(Money.text(model.myShare, currency: false)).dsText(DS.Font.tLabelStrong)
                    .monospacedDigit().foregroundStyle(DS.Color.ink)
                    .minimumScaleFactor(EntrySpec.amountMinimumScale)
                DS.Icon.chevron.view(size: DS.Font.tCaption.size, color: DS.Color.chevron)
            }
            .lineLimit(1)
            .padding(.leading, EntrySpec.compactPadding)
            .padding(.trailing, EntrySpec.trailingPadding)
            .frame(minHeight: DS.Size.ctaH)
            .dsSurface(DS.Color.surface, radius: DS.Radius.m)
        }
        .buttonStyle(EntryTactileButtonStyle())
        .accessibilityLabel("我承担")
        .accessibilityValue(Money.text(model.myShare))
        .accessibilityHint("平分金额或调整个人实付")
    }
}

/// Spec-Redlines 胶囊: 34 high, 14 each side, surface; the open one turns `selected`.
/// Internal so the design-system gallery shows the real pill.
struct EntryPill: View {
    let title: String?
    var icon: DS.Icon? = nil
    var suffix: String? = nil
    var selected = false
    var chevron = false
    /// Canvas Q-Day: a day other than today reads in accent-soft, so a backdated bill shows it.
    var accent = false
    var label: String? = nil
    var anchor: EntryDrawer? = nil
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: EntrySpec.gap) {
                if let icon { icon.view(size: title == nil ? EntrySpec.moreIcon : EntrySpec.pillIcon, color: DS.Color.ink2) }
                if let title {
                    (Text(title) + Text(suffix ?? "").foregroundStyle(DS.Color.ink3))
                        .dsText(DS.Font.tPill).monospacedDigit()
                        .fontWeight(accent ? .semibold : nil)
                        .foregroundStyle(accent ? DS.Color.ink : DS.Color.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(EntrySpec.amountMinimumScale)
                }
                if chevron { DS.Icon.chevronDown.view(size: EntrySpec.pillChevron, color: DS.Color.ink3) }
            }
            .padding(.horizontal, title == nil ? .zero : EntrySpec.pillInset)
            .frame(minWidth: title == nil ? EntrySpec.moreWidth : nil, minHeight: DS.Size.pillH)
            .dsPill(selected ? DS.Color.selected : accent ? DS.Color.accentSoft : DS.Color.surface)
            .modifier(EntryOptionalAnchor(drawer: anchor))
            .padding(.vertical, EntrySpec.pillHitInset)
            .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin)
            .modifier(EntryOptionalAnchor(drawer: anchor, hit: true))
        }
        .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
        .accessibilityLabel(label ?? title ?? "")
        .accessibilityHint(hint)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct EntryOptionalAnchor: ViewModifier {
    let drawer: EntryDrawer?
    var hit = false
    func body(content: Content) -> some View {
        if let drawer { if hit { content.entryHit(drawer) } else { content.entryAnchor(drawer) } } else { content }
    }
}

/// Main.dc.html 例外胶囊: 「待报销 ×」 — the label reopens the list, × clears it.
struct EntryFlagPill: View {
    let title: String
    let pillFocus: AccessibilityFocusState<EntryDrawer?>.Binding
    let open: () -> Void
    let clear: () -> Void

    var body: some View {
        HStack(spacing: .zero) {
            Button(action: open) {
                Text(title).dsText(DS.Font.tPill).fontWeight(.semibold).foregroundStyle(DS.Color.warnInk)
                    .lineLimit(1)
                    .padding(.leading, EntrySpec.flagLeading).padding(.trailing, EntrySpec.flagGap)
                    .frame(minHeight: DS.Size.tapMin)
            }
            .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
            .accessibilityFocused(pillFocus, equals: .more)
            .accessibilityHint("换一个选项")
            Button(action: clear) {
                DS.Icon.close.view(size: EntrySpec.flagClearIcon, color: DS.Color.warnInk)
                    .frame(width: EntrySpec.flagClear, height: DS.Size.tapMin)
            }
            .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
            .accessibilityLabel("去掉" + title)
        }
        .frame(height: DS.Size.pillH)
        .background(DS.Color.warnSoft, in: DS.Shape.pill)
        .entryAnchor(.more)
        .frame(minHeight: DS.Size.tapMin)
        .entryHit(.more)
    }
}

private struct EntryPillsRowView: View {
    let model: EntrySheetViewModel
    let calendarFocus: FocusState<EntryCalendarFocus?>.Binding
    let pillFocus: AccessibilityFocusState<EntryDrawer?>.Binding

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.pillsRow)
        FlowLayout {
            if !model.draft.isRoute {
                let account = model.account(model.draft.accountID)
                EntryPill(title: account?.name ?? "账户", icon: account?.kind.icon ?? .acctWallet,
                          selected: model.drawer == .source, chevron: true, anchor: .source,
                          hint: "选择这笔账的账户") { model.toggleDrawer(.source) }
                    .accessibilityFocused(pillFocus, equals: .source)
                    .accessibilityIdentifier("entryAccountPill")
            }
            EntryPill(title: model.dayLabel, icon: .time, suffix: model.draft.repeatMonthly ? " · 每月" : nil,
                      selected: model.drawer == .calendar, chevron: true,
                      accent: Dates.day(model.draft.date) != Dates.day(model.now), anchor: .calendar,
                      hint: model.drawer == .calendar ? "收起日历" : "选择日期和重复选项") { model.toggleDrawer(.calendar) }
                .focused(calendarFocus, equals: .timePill)
                .accessibilityFocused(pillFocus, equals: .calendar)
                .accessibilityIdentifier("entryTimePill")
            if let flag = flagTitle {
                EntryFlagPill(title: flag, pillFocus: pillFocus, open: { model.toggleDrawer(.more) }, clear: clearFlag)
            } else if hasMore {
                EntryPill(title: nil, icon: .more, selected: model.drawer == .more, label: "更多选项", anchor: .more,
                          hint: "列出全部选项") { model.toggleDrawer(.more) }
                    .accessibilityFocused(pillFocus, equals: .more)
                    .accessibilityIdentifier("entryMorePill")
            }
        }
    }

    private var hasMore: Bool {
        model.draft.type == .expense || (model.draft.type == .income && model.draft.originalNature == nil) || model.receiptPhoto != nil
    }

    private var flagTitle: String? {
        if model.draft.type == .expense, let person = model.draft.lendTo { return "借给" + person }
        if model.draft.type == .expense { return model.draft.exception?.title }
        if model.draft.type == .income && model.draft.incomeNextCycle { return EntryMoreList.nextCycle }
        return nil
    }

    private func clearFlag() {
        if model.draft.type == .income { model.draft.incomeNextCycle = false } else { model.clearException() }
    }
}

/// Spec-Redlines 弹出列表 · 账户: name, balance, a check on the current one. Picking closes it.
private struct EntryAccountList: View {
    let model: EntrySheetViewModel
    let destination: Bool
    let firstFocus: AccessibilityFocusState<Bool>.Binding

    var body: some View {
        let accounts = model.accounts(destination: destination)
        let selectedID = destination ? model.draft.destinationID : model.draft.accountID
        VStack(spacing: .zero) {
            ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                Button { model.selectAccount(account.id, destination: destination) } label: {
                    HStack(spacing: DS.Space.s12) {
                        account.kind.icon.view(size: DS.Size.icon, color: DS.Color.iconQuiet)
                        Text(account.name).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink)
                            .lineLimit(1).dsFillWidth()
                        Text(Money.text(Finance.balance(account, in: model.ledger, at: model.now), currency: false))
                            .dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3).fixedSize()
                        DS.Icon.done.view(size: EntrySpec.checkIcon, color: DS.Color.accentInk)
                            .opacity(account.id == selectedID ? 1 : 0)
                    }
                    .padding(.horizontal, DS.Space.s16)
                    .frame(minHeight: EntrySpec.accountRow)
                    .overlay(alignment: .bottom) {
                        if index < accounts.count - 1 {
                            DS.Color.separator.frame(height: DS.Stroke.hairline)
                                .padding(.leading, DS.Size.icon + DS.Space.s12)
                                .padding(.leading, DS.Space.s16)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                .accessibilityAddTraits(account.id == selectedID ? .isSelected : [])
                .dsAccessibilityFocus(index == 0 ? firstFocus : nil)
            }
        }
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .dsShadow(DS.Shadow.float)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(destination ? "转入账户" : "账户")
    }
}

/// Spec-Redlines 弹出列表 · ···: every option at once, the current one checked.
private struct EntryMoreList: View {
    static let nextCycle = "计入下周期"
    let model: EntrySheetViewModel
    let firstFocus: AccessibilityFocusState<Bool>.Binding

    private struct Option: Identifiable {
        let id: String
        let icon: DS.Icon
        let selected: Bool
        /// Opens a page of its own instead of setting something: a chevron, not a check.
        var opens = false
        let pick: () -> Void
    }

    private var options: [Option] {
        let photo = model.receiptPhoto == nil ? [] : [Option(id: "截图", icon: .screenshot, selected: false, opens: true) {
            model.drawer = nil
            model.viewingPhoto = true
        }]
        return choices + photo
    }

    private var choices: [Option] {
        if model.draft.type == .income {
            guard model.draft.originalNature == nil else { return [] }
            return [Option(id: Self.nextCycle, icon: .cycle, selected: model.draft.incomeNextCycle) {
                model.draft.incomeNextCycle.toggle()
                model.drawer = nil
            }]
        }
        guard model.draft.type == .expense else { return [] }
        let icons: [EntryException: DS.Icon] = [.reserve: .saveFirst, .reimbursement: .reimburse, .split: .split]
        let flags = EntryException.allCases.map { exception in
            Option(id: exception.title, icon: icons[exception] ?? .more, selected: model.draft.exception == exception) {
                model.choose(exception)
            }
        }
        // Canvas Q-Lend: 借出 asks 借给谁 next; only a new bill can be a lend.
        guard model.editingID == nil else { return flags }
        return flags + [Option(id: "借出", icon: .acctReceivable, selected: model.draft.lendTo != nil) { model.drawer = .lend }]
    }

    var body: some View {
        let options = options
        VStack(spacing: .zero) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                Button(action: option.pick) {
                    HStack(spacing: DS.Space.s12) {
                        option.icon.view(size: EntrySpec.checkIcon, color: DS.Color.ink2)
                        Text(option.id).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink).dsFillWidth()
                        if option.opens {
                            DS.Icon.chevron.view(size: EntrySpec.checkIcon, color: DS.Color.chevron)
                        } else {
                            DS.Icon.done.view(size: EntrySpec.checkIcon, color: DS.Color.accentInk)
                                .opacity(option.selected ? 1 : 0)
                        }
                    }
                    .padding(.horizontal, DS.Space.s16)
                    .frame(minHeight: EntrySpec.listRow)
                    .overlay(alignment: .bottom) {
                        if index < options.count - 1 {
                            DS.Color.separator.frame(height: DS.Stroke.hairline)
                                .padding(.leading, DS.Size.icon + DS.Space.s12)
                                .padding(.leading, DS.Space.s16)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                .accessibilityAddTraits(option.selected ? .isSelected : [])
                .accessibilityIdentifier("entryMore_" + option.id)
                .dsAccessibilityFocus(index == 0 ? firstFocus : nil)
            }
        }
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .dsShadow(DS.Shadow.float)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("更多选项")
    }
}

/// Canvas Q-Lend 借给谁: people lent to before with what they still owe, then a line for a new name.
private struct EntryLendList: View {
    @Bindable var model: EntrySheetViewModel
    let firstFocus: AccessibilityFocusState<Bool>.Binding
    @State private var name = ""

    var body: some View {
        let people = model.borrowers
        VStack(spacing: .zero) {
            Text("借给谁").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink3)
                .padding(.horizontal, DS.Space.s16)
                .frame(maxWidth: .infinity, minHeight: EntrySpec.lendHeader, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .dsAccessibilityFocus(firstFocus)
            ForEach(people, id: \.name) { person in
                Button { model.lend(to: person.name) } label: {
                    HStack(spacing: DS.Space.s12) {
                        Text(person.name).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink).lineLimit(1).dsFillWidth()
                        if person.owed > 0 {
                            Text("欠 " + Money.text(person.owed, currency: false))
                                .dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3).fixedSize()
                        }
                    }
                    .padding(.horizontal, DS.Space.s16)
                    .frame(minHeight: EntrySpec.listRow)
                    .overlay(alignment: .bottom) {
                        DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
                .accessibilityAddTraits(model.draft.lendTo == person.name ? .isSelected : [])
                .accessibilityIdentifier("entryLend_" + person.name)
            }
            HStack(spacing: DS.Space.s8) {
                DS.Icon.add.view(size: EntrySpec.checkIcon, color: DS.Color.accentInk)
                // Never lent to anyone: only this line, ready to type.
                DSInlineTextField(title: "新的人", text: $name, autoFocus: people.isEmpty, embedded: true,
                                  font: DS.Font.tLabel) { model.lend(to: name) }
                    .submitLabel(.done)
                    .accessibilityIdentifier("entryLendNew")
            }
            .padding(.horizontal, DS.Space.s16)
            .frame(minHeight: EntrySpec.listRow)
        }
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .dsShadow(DS.Shadow.float)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("借给谁")
    }
}

private struct EntryExpandedPanelView: View {
    @Bindable var model: EntrySheetViewModel

    var body: some View {
        Group {
            switch model.drawer {
            case .split:
                VStack(alignment: .leading, spacing: DS.Space.s8) {
                    HStack {
                        Text("总金额").dsText(DS.Font.tPill)
                        Spacer()
                        Text(Money.text(model.money)).dsText(DS.Font.tLabelStrong).monospacedDigit()
                        EntryPill(title: "平分", hint: "按\(model.splitCount) 人平均计算") {
                            model.draft.personalShare = ""
                            model.drawer = nil
                        }
                    }
                    HStack {
                        Text("个人实付").dsText(DS.Font.tPill)
                        // Spec K15: the 4×4 keypad below types here while the panel is open.
                        Text(model.shareText.isEmpty ? "0.00" : model.shareText)
                            .dsText(DS.Font.tLabelStrong).monospacedDigit()
                            .foregroundStyle(model.shareText.isEmpty ? DS.Color.ink3 : DS.Color.ink)
                            .frame(maxWidth: .infinity, minHeight: DS.Size.tapMin, alignment: .trailing)
                            .padding(.horizontal, DS.Space.s12)
                            .overlay(RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous).strokeBorder(DS.Color.accent, lineWidth: DS.Stroke.focus))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("个人实付")
                            .accessibilityValue(model.shareText.isEmpty ? "未填" : model.shareText)
                            .accessibilityIdentifier("entryPersonalShare")
                        EntryPill(title: nil, icon: .done, label: "完成分摊", hint: "保留个人实付") { model.drawer = nil }
                    }
                }
                .foregroundStyle(DS.Color.ink)
            default: EmptyView()
            }
        }
    }
}

/// Spec-Redlines 副作用行: 30 high when there is one, otherwise nothing.
private struct EntryInvestmentSideView: View {
    let model: EntrySheetViewModel
    let direction: EntrySheetViewModel.InvestmentDirection

    var body: some View {
        let choices: [(SavingsSide, String)] = direction == .buy
            ? [(.spendable, "从还能花出"), (.savings, "从存着出")]
            : [(.spendable, "进还能花"), (.savings, "回存着")]
        DSSegmented(choices: choices,
                    selection: Binding(get: { model.effectiveSavingsSide }, set: { model.selectSavingsSide($0) }),
                    width: nil,
                    identifier: { "entryInvestmentSide_" + $0.rawValue })
    }
}

private struct EntryEffectLineView: View {
    let model: EntrySheetViewModel
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.effectLine)
        Group {
            if let card = model.repaymentTarget {
                EntryPill(title: "记成还款", icon: .acctCredit, suffix: " · " + card.name, accent: true,
                          hint: "改成从现金账户还到 " + card.name) { model.switchToRepayment() }
                    .frame(maxWidth: .infinity, minHeight: EntrySpec.effectHeight)
                    .transition(.opacity)
                    .accessibilityIdentifier("entryRepaymentHint")
            } else if let investment = model.investmentPreviewText {
                Text(investment.text)
                    .dsText(DS.Font.tSub).monospacedDigit()
                    .foregroundStyle(investment.warning ? DS.Color.warnInk : DS.Color.ink3)
                    .lineLimit(1).minimumScaleFactor(EntrySpec.amountMinimumScale)
                    .padding(.horizontal, investment.warning ? DS.Space.s12 : .zero)
                    .padding(.vertical, investment.warning ? DS.Space.s4 : .zero)
                    .background(investment.warning ? DS.Color.warnSoft : Color.clear, in: DS.Shape.pill)
                    .frame(maxWidth: .infinity, minHeight: EntrySpec.effectHeight)
                    .transition(.opacity)
                    .accessibilityIdentifier(model.reserveShortageForInvestment ? "entryReserveShortage" : "entryInvestmentEffect")
            } else if let deposited = model.depositedThisCycle {
                Text("算作存入 · 本期已存 " + Money.text(deposited, currency: false))
                    .dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: EntrySpec.effectHeight)
                    .transition(.opacity)
            } else if let lend = model.lendEffect {
                Text(lend.text)
                    .dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
                    .lineLimit(1).minimumScaleFactor(EntrySpec.amountMinimumScale)
                    .frame(maxWidth: .infinity, minHeight: EntrySpec.effectHeight)
                    .transition(.opacity)
                    .accessibilityIdentifier("entryLendEffect")
            } else if let effect = model.effect {
                DSEffectLine(effect: effect)
                    .frame(minHeight: EntrySpec.effectHeight)
                    .transition(.opacity)
            }
        }
        .animation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity),
                   value: model.effect != nil || model.depositedThisCycle != nil || model.lendEffect != nil || model.investmentPreviewText != nil
                       || model.repaymentTarget != nil)
    }
}

/// B-Edit 记完余额: under the effect line, only while editing a saved bill. Reads `balanceAfter` alone,
/// so typing an amount redraws this row and nothing else.
private struct EntryBalanceLineView: View {
    let model: EntrySheetViewModel

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.balanceLine)
        BalanceAfterLine(lines: model.balanceAfter)
    }
}

/// 记完余额 3,240.00 · 记完欠 1,280.00 · 记完 招商储蓄卡 2,240.00 · 余额宝 13,000.00, in the 副作用行 look
/// (tSub, ink3, tabular digits, 30 high, centred). Numbers roll as the draft changes; another account
/// crossfades the whole row. From AX1 a transfer takes one row per account.
struct BalanceAfterLine: View {
    let lines: [BalanceAfterEntry.Line]
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if !lines.isEmpty {
                rows
                    .id(lines.map(\.accountID))
                    .transition(.opacity.animation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity)))
            }
        }
        .dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
        .frame(maxWidth: .infinity)
        .animation(DSMotion.animation(.number, reduceMotion: reduced), value: lines.map(\.balance))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("entryBalanceAfter")
    }

    /// One Text per row: the words stay put, only changed digits roll, and at large sizes a row wraps
    /// as one sentence. From AX1 a transfer gives each account its own row.
    @ViewBuilder private var rows: some View {
        if lines.count == 1, let line = lines.first {
            row((line.owes ? "记完欠 " : "记完余额 ") + text(line), value: line.balance)
        } else if typeSize.isAccessibilitySize {
            perAccount
        } else {
            // A transfer stays on one line while both balances fit; otherwise each account gets its own row,
            // so the second balance is never cut off.
            ViewThatFits(in: .horizontal) {
                row("记完 " + lines.map { $0.accountName + " " + text($0) }.joined(separator: " · "),
                    value: lines.first?.balance ?? 0)
                perAccount
            }
        }
    }

    private var perAccount: some View {
        VStack(spacing: .zero) {
            ForEach(lines, id: \.accountID) { line in
                row("记完 " + line.accountName + " " + text(line), value: line.balance)
            }
        }
    }

    private func row(_ words: String, value: Int64) -> some View {
        Text(words)
            .contentTransition(.numericText(value: Double(value)))
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1).truncationMode(.tail)
            .multilineTextAlignment(.center)
            .frame(minHeight: EntrySpec.effectHeight)
    }

    /// A single owing card reads 记完欠 + what is owed; beside another account (还款) it keeps its sign.
    private func text(_ line: BalanceAfterEntry.Line) -> String {
        if line.owes && lines.count == 1 { return Money.text(-line.balance, currency: false) }
        return (line.balance < 0 ? "−" : "") + Money.text(abs(line.balance), currency: false)
    }

    private var spoken: String {
        if lines.count == 1, let line = lines.first { return (line.owes ? "记完欠 " : "记完余额 ") + text(line) + " 元" }
        return "记完 " + lines.map { $0.accountName + " " + text($0) + " 元" }.joined(separator: "，")
    }
}

private struct EntryKeypadTrayView: View {
    let model: EntrySheetViewModel
    let safeBottom: CGFloat
    let save: () -> Void
    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.keypad)
        DSKeypad(saveReady: model.canSave, onKey: model.pressAmountKey, onSave: save)
            .padding(.bottom, safeBottom)
            .background(DS.Color.tray)
    }
}

struct DSKeypad: View {
    enum Variant { case entry, digits }
    var pressedKey: String?
    var canSave = true
    /// When set, 记下 always answers: ready shows accent, not ready shows the quiet key and the press explains why.
    var saveReady: Bool? = nil
    var onKey: (String) -> Void = { _ in }
    var variant: Variant = .entry
    var onSave: () -> Void = {}
    private var keys: [String] {
        switch variant {
        case .entry: ["1", "2", "3", "⌫", "4", "5", "6", "+", "7", "8", "9", "−", ".", "0", "00", "记下"]
        case .digits: ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "⌫"]
        }
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.s8), count: variant == .entry ? DSLayout.keypadColumns : DSLayout.digitKeypadColumns), spacing: DS.Space.s8) {
            ForEach(keys, id: \.self) { key in
                if key == "⌫" {
                    EntryBackspaceKey { onKey(key) }
                } else {
                    Button {
                        if key == "记下" { onSave() } else { onKey(key) }
                    } label: {
                        EntryKeyLabel(key: key, ready: saveReady ?? true).scaleEffect(key == pressedKey ? DSMotion.Press.scale : 1)
                    }
                    .buttonStyle(EntryTactileButtonStyle())
                    .accessibilityLabel(spoken(key))
                    .accessibilityHint(key == "记下" ? "保存并关闭录入面板" : "输入" + spoken(key))
                    .accessibilityIdentifier(key == "记下" ? "saveQuickEntry" : "keypad_" + (key == "−" ? "-" : key))
                    .disabled(key == "记下" && saveReady == nil && !canSave)
                }
            }
        }
        .padding(DS.Space.s8)
        .background(DS.Color.tray)
    }

    private func spoken(_ key: String) -> String {
        switch key {
        case "记下": "记下这一笔"
        case "+": "加"
        case "−": "减"
        case ".": "小数点"
        case "00": "两个零"
        default: key
        }
    }
}

private struct EntryBackspaceKey: View {
    let remove: () -> Void

    var body: some View {
        Button(action: remove) { EntryKeyLabel(key: "⌫") }
            .buttonStyle(EntryBackspaceStyle())
            .accessibilityLabel("删除")
            .accessibilityHint("删除最后一位，按住连续删除")
            .accessibilityIdentifier("keypad_⌫")
    }
}

private struct EntryBackspaceStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        EntryBackspacePress(configuration: configuration)
    }
}

private struct EntryBackspacePress: View {
    let configuration: PrimitiveButtonStyle.Configuration
    /// False once the sheet takes the drag: this press is void, no repeat and no release delete.
    @Environment(\.isEnabled) private var isEnabled
    @GestureState private var fingerDown = false
    @State private var withinKey = true
    @State private var didRepeat = false

    var body: some View {
        configuration.label
            .modifier(EntryPressEffect(pressed: fingerDown && withinKey, haptic: DSMotion.Press.haptic))
            .gesture(DragGesture(minimumDistance: .zero)
                .updating($fingerDown) { _, pressed, _ in pressed = true }
                .onChanged { value in
                    let travel = hypot(value.translation.width, value.translation.height)
                    if travel > EntrySpec.keyHoldTravel { withinKey = false }
                }
                .onEnded { _ in
                    if withinKey && !didRepeat && isEnabled { configuration.trigger() }
                    withinKey = true
                    didRepeat = false
                })
            .onChange(of: isEnabled) { _, enabled in if !enabled { withinKey = false } }
            .onChange(of: fingerDown) { _, pressed in
                if pressed { didRepeat = false }
                else { withinKey = true }
            }
            .task(id: fingerDown && withinKey) {
                guard fingerDown, withinKey, isEnabled else { return }
                do {
                    try await Task.sleep(for: EntrySpec.backspaceDelay)
                    while !Task.isCancelled && isEnabled {
                        didRepeat = true
                        configuration.trigger()
                        try await Task.sleep(for: EntrySpec.backspaceInterval)
                    }
                } catch {}
            }
            .accessibilityAction { configuration.trigger() }
    }
}

private struct EntryKeyLabel: View {
    @Environment(\.dsReduceMotion) private var reduced
    let key: String
    var ready = true
    private var isSave: Bool { key == "记下" }
    private var fill: Color {
        if isSave { return ready ? DS.Color.accent : DS.Color.keyFn }
        return ["⌫", "+", "−"].contains(key) ? DS.Color.keyFn : DS.Color.key
    }

    var body: some View {
        Group {
            if key == "⌫" {
                DS.Icon.backspace.view(size: EntrySpec.backspaceIcon, color: DS.Color.ink)
            } else {
                Text(key).dsText(isSave ? DS.Font.tTitle : DS.Font.nKey)
                    .foregroundStyle(isSave ? (ready ? DS.Color.onAccent : DS.Color.ink3) : DS.Color.ink)
                    .lineLimit(1).minimumScaleFactor(EntrySpec.amountMinimumScale)
            }
        }
        .frame(maxWidth: .infinity, minHeight: DS.Size.keyH)
        .dsSurface(fill, radius: DS.Radius.s)
        .dsShadow(DS.Shadow.key)
        .animation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity), value: ready)
    }
}

/// Main.dc.html 全部分类: only for picking. A category with subcategories opens them in place;
/// 编辑 › pushes 分类管理.
struct EntryCategoryPanelView: View {
    @Bindable var model: EntrySheetViewModel
    let safeBottom: CGFloat
    let maxHeight: CGFloat
    var confirm: (() -> Void)? = nil
    /// VoiceOver: the panel's title, when the panel is the whole sheet (M42).
    var titleFocus: AccessibilityFocusState<Bool>.Binding? = nil
    var onScrollChange: (EntryFormScroll) -> Void = { _ in }
    @Environment(\.dsReduceMotion) private var reduced
    /// The circles are scrolled to the top: a pull down there closes the panel rather than scrolling.
    @State private var scroll = EntryFormScroll()

    var body: some View {
        let _ = EntryRenderDiagnostics.hit(.categoryPanel)
        let rows = stride(from: 0, to: model.categories.count, by: EntrySpec.categoryColumns).map {
            Array(model.categories[$0..<min($0 + EntrySpec.categoryColumns, model.categories.count)])
        }
        VStack(spacing: .zero) {
            EntryGrabber()
            HStack {
                Text("分类").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { model.managingCategories = true } label: {
                    HStack(spacing: DS.Space.s4) {
                        Text("编辑").dsText(DS.Font.tLabelStrong)
                        DS.Icon.chevron.view(size: EntrySpec.flagClearIcon, color: DS.Color.accentInk)
                    }
                    .foregroundStyle(DS.Color.accentInk)
                    .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin, alignment: .trailing)
                }
                .buttonStyle(EntryTactileButtonStyle())
                .accessibilityIdentifier("entryCategoryManage")
            }
            .frame(height: EntrySpec.panelHeader)
            .padding(.horizontal, DS.Space.s20)
            .contentShape(Rectangle())
            ViewThatFits(in: .vertical) {
                categoryRows(rows)
                    .padding(.bottom, safeBottom + DS.Space.s8)
                ScrollView {
                    categoryRows(rows)
                        .padding(.bottom, safeBottom + DS.Space.s8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .modifier(EntryFormScrollTop(formScroll: $scroll))
                .onAppear { scroll.scrolls = true }
                .onDisappear { scroll = EntryFormScroll() }
            }
        }
        .frame(maxHeight: min(maxHeight, EntrySpec.categoryPanelHeight), alignment: .top)
        .clipShape(EntrySheetShape.top)
        .background { EntrySheetShape.paper }
        .animation(DSMotion.animation(.accordion, reduceMotion: reduced), value: model.expandedCategory)
        .onChange(of: scroll) { _, value in onScrollChange(value) }
        .onAppear {
            #if os(iOS)
            if !model.managingCategories {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("entryCategoryPicker")
        .accessibilityAction(.escape) {
            if confirm == nil { model.dismissCategoryPanel() }
        }
        .onKeyPress(.escape) {
            guard confirm == nil else { return .ignored }
            model.dismissCategoryPanel()
            return .handled
        }
    }

    private func categoryRows(_ rows: [[YubaiCore.Category]]) -> some View {
        VStack(spacing: .zero) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                HStack(alignment: .top, spacing: .zero) {
                    ForEach(row) { category in
                        EntryCategoryCircle(name: category.name, icon: category.entryIcon,
                                            selected: model.draft.category == category.name) { pick(category) }
                            // VoiceOver: the panel's first circle, when the panel is the whole sheet (M42).
                            .modifier(OptionalAccessibilityFocus(binding: category.id == model.categories.first?.id ? titleFocus : nil))
                    }
                    ForEach(row.count..<EntrySpec.categoryColumns, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: DS.Stroke.hairline).accessibilityHidden(true)
                    }
                }
                .padding(.vertical, EntrySpec.panelRowInset)
                .padding(.horizontal, EntrySpec.categoryInset)
                if let open = row.first(where: { $0.name == model.expandedCategory }) {
                    chips(open)
                        .clipped()
                        .transition(.opacity)
                }
            }
        }
    }

    private func pick(_ category: YubaiCore.Category) {
        model.pickInPanel(category)
        if category.subcategories.isEmpty { confirm?() }
    }

    private func chips(_ category: YubaiCore.Category) -> some View {
        FlowLayout(centered: false) {
            chip("只记" + category.name, selected: model.draft.category == category.name && model.draft.subcategory == nil) {
                model.pickInPanel(category.name, subcategory: nil)
                confirm?()
            }
            ForEach(category.subcategories, id: \.self) { name in
                chip(name, selected: model.draft.category == category.name && model.draft.subcategory == name) {
                    model.pickInPanel(category.name, subcategory: name)
                    confirm?()
                }
            }
        }
        .padding(DS.Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .padding(.horizontal, EntrySpec.panelChipsMargin)
        .padding(.top, EntrySpec.panelChipsTop)
        .padding(.bottom, EntrySpec.panelBottom)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).dsText(DS.Font.tPill)
                .fontWeight(selected ? .semibold : .regular)
                .foregroundStyle(selected ? DS.Color.accentInk : DS.Color.ink2)
                .fixedSize()
                .padding(.horizontal, EntrySpec.panelChipInset)
                .frame(height: DS.Size.chipH)
                .dsPill(selected ? DS.Color.accentSoft : DS.Color.surface)
                .frame(minHeight: DS.Size.tapMin)
        }
        .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension YubaiCore.Category {
    /// This category's icon in the open ledger: its pick, else what its name or symbol means, else the tag.
    var entryIcon: DS.Icon {
        CategoryIcons.current[DS.Icon.CategoryKey(name: name, income: income)] ?? DS.Icon(ledgerCategory: self)
    }
}

/// `.accessibilityFocused` for a binding that may not be there.
private struct OptionalAccessibilityFocus: ViewModifier {
    let binding: AccessibilityFocusState<Bool>.Binding?

    func body(content: Content) -> some View {
        if let binding { content.accessibilityFocused(binding) } else { content }
    }
}

/// The sheet's paper. While the system keyboard is up the paper runs on behind it to the screen's bottom edge,
/// so the keyboard's rounded corners show the sheet, not the scrim.
enum EntrySheetShape {
    static let top = UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous)
    static var paper: some View {
        top.fill(DS.Color.bg).ignoresSafeArea(.keyboard, edges: .bottom)
    }
}
