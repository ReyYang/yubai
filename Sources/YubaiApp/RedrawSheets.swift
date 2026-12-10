import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// The root's reveal sheets: 加固定收支 / 改固定收支 and 拍小票. The lock hides them without taking them down,
/// so after unlocking the draft is as it was and the sheet does not reveal again; one that already saved is
/// dropped as the app locks (see the root's background handler).
struct RevealSheetHosts: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @State private var openings = FixedFlowOpening.Cache()

    func body(content: Content) -> some View {
        let locked = store.ledger.locked
        return content.overlay {
            Group { sheets }
                .opacity(locked ? 0 : 1)
                .allowsHitTesting(!locked)
                .accessibilityHidden(locked)
                // Locking hides the draft at once (nothing to read on the way out); unlocking fades it in with the lock's
                // own fade, so it does not pop in over it.
                .animation(locked ? nil : DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity), value: locked)
        }
    }

    @ViewBuilder private var sheets: some View {
        ZStack {
            if let request = store.navigation.fixedFlowEditor {
                FixedFlowEditor(store: store, requestID: request.id, planID: request.planID,
                                opening: openings.opening(for: request, store: store), close: {
                    if store.navigation.fixedFlowEditor?.id == request.id { store.navigation.fixedFlowEditor = nil }
                })
                .id(request.id)
            }
            if let request = store.navigation.receipt {
                ReceiptCaptureFlow(store: store, request: request, close: {
                    if store.navigation.receipt?.id == request.id { store.navigation.receipt = nil }
                })
                .id(request.id)
            }
        }
    }
}

/// 旧页面重画 · 第二轮: the full-height self-drawn sheet 加固定收支 and 拍小票 open in. It opens by the M42 reveal
/// (base revealed from the bottom, content fading in place) with #147's scrim block, follows the finger 1:1 once
/// the content is scrolled to its top and the pull is past 6 pt, and with unsaved changes springs back and asks.
struct RevealSheetContainer<Content: View>: View {
    let motion: EntrySheetMotion
    /// The sheet's top below the safe area's top edge (negative: above it).
    var top: CGFloat = .zero
    /// Unsaved changes: closing asks first.
    let dirty: Bool
    let askDiscard: () -> Void
    /// The sheet took a drag over: the keyboard goes down first.
    var onDragStart: () -> Void = {}
    /// The close spring has finished.
    let onClose: () -> Void
    /// The content gets whether its scroll is at the top to keep updated, and the bottom safe area it pads for.
    @ViewBuilder let content: (Binding<Bool>, CGFloat) -> Content
    @Environment(\.dsReduceMotion) private var reduced
    @State private var atTop = true
    /// nil until a drag decides; true once the sheet took it over, false when it stays with the content.
    @State private var dragOwned: Bool?
    /// Goes false however the drag ends, including when the system cancels it without `onEnded`.
    @GestureState private var dragging = false

    var body: some View {
        // The outer reader keeps out of the keyboard, the inner one ignores it: the inner is taller by how far the
        // keyboard rises past the bottom safe area. Read in the same layout pass, the form follows the system keyboard.
        GeometryReader { outer in
            GeometryReader { geo in
                let bottom = geo.safeAreaInsets.bottom
                let rise = max(.zero, geo.size.height - outer.size.height)
                ZStack(alignment: .bottom) {
                    EntryScrimView(motion: motion, color: DS.Color.scrim, close: requestClose)
                        .ignoresSafeArea()
                    RevealSheetContent(atTop: $atTop, bottom: bottom, content: content)
                        // The sheet and its base stay put; its content's safe area ends above the keyboard, so the form
                        // scrolls clear of it and the bottom button rides `DS.Space.s8` over it. The gap grows with
                        // the keyboard's first 8 pt, so an interactive pull-down lands at rest without a step.
                        .safeAreaPadding(.bottom, rise + min(rise, DS.Space.s8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .background(DS.Color.bg)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous))
                        // Once the sheet owns the drag, the control under the finger lets go and the form stops scrolling.
                        .disabled(dragOwned == true)
                        .simultaneousGesture(drag, including: .all)
                        .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: onClose, fill: DS.Color.bg))
                        .padding(.top, geo.safeAreaInsets.top + top)
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape, requestClose)
                }
                .ignoresSafeArea(.container, edges: [.top, .bottom])
            }
            // The keyboard rises over the sheet; the sheet itself never moves for it.
            .ignoresSafeArea(.keyboard)
        }
        .onChange(of: dragging) { _, active in
            guard !active else { return }
            // Cleared after the touch is fully over, so the control under the finger stays off through its release.
            dragOwned = nil
            motion.settleIfDragging(reduced: reduced)
        }
    }

    /// The scrim, 关闭 and VoiceOver's escape: with unsaved changes ask first.
    func requestClose() {
        if dirty { askDiscard() } else { motion.close(reduced: reduced, onClose: onClose) }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                if dragOwned == nil {
                    let vertical = abs(value.translation.height) > abs(value.translation.width)
                    dragOwned = vertical && value.translation.height > 0 && atTop
                    // After this gesture update: a keyboard dropped inside it would snap its safe area to the bottom
                    // at once, and the form would fall behind the keyboard instead of riding down with it.
                    if dragOwned == true { Task { @MainActor in onDragStart() } }
                }
                if dragOwned == true { motion.drag(value) }
            }
            .onEnded { value in
                guard dragOwned == true else { return }
                let wouldClose = motion.willDismiss(value)
                motion.release(value, reduced: reduced, canClose: !dirty, onClose: onClose)
                if wouldClose && dirty { askDiscard() }
            }
    }
}

/// The sheet's content in a view of its own: its inputs do not change with the keyboard, so the keyboard moving
/// relayouts the form without building it again.
private struct RevealSheetContent<Content: View>: View {
    @Binding var atTop: Bool
    let bottom: CGFloat
    let content: (Binding<Bool>, CGFloat) -> Content

    var body: some View { content($atTop, bottom) }
}

/// Keeps a sheet's `atTop` current: only a scroll resting at its top lets a downward pull move the sheet.
struct RevealScrollTop: ViewModifier {
    @Binding var atTop: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top <= 1 } action: { _, top in
                atTop = top
            }
        } else {
            // The Mac test build cannot read the offset: never claim the top, so a drag always stays with the scroll.
            content.onAppear { atTop = false }
        }
    }
}

/// The sheets' title row: grabber, then the title at 20 and an optional trailing control. canvas C1-Plan / C1-Receipt
struct RevealSheetHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(spacing: .zero) {
            EntryGrabber()
            HStack(spacing: DS.Space.s8) {
                Text(title).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: .zero)
                trailing()
            }
            .frame(height: RedrawSpec.confirmHeader)
            .padding(.leading, DS.Space.s20).padding(.trailing, DS.Space.s8)
        }
    }
}

/// 关闭 in a sheet's title row: the 20 pt cross in a 44 pt target.
struct RevealSheetCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DSIconView(icon: .close, size: DS.Size.icon, color: DS.Color.ink2)
                .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                .contentShape(Rectangle())
        }
        .dsPressStyle()
        .accessibilityLabel("关闭")
    }
}

/// The sheets' primary pill: full width, 50 high, dimmed while it cannot act.
struct RevealPrimaryButton: View {
    let title: String
    var enabled = true
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.onAccent).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
                .dsPill(DS.Color.accent)
                .opacity(enabled ? 1 : RedrawSpec.disabledOpacity)
                .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }
}

/// 不保存改动？: a half sheet over the editor with one consequence line, 继续改 and 不保存. canvas C1-Plan-Discard
struct RevealDiscardSheet: View {
    let title: String
    let consequence: String?
    /// What the warning button does: 不保存, or 重拍 for a retake that replaces the rows.
    var leaveTitle = "不保存"
    /// 继续改: the editor stays as it was.
    let keep: () -> Void
    /// 不保存: the editor closes without writing.
    let leave: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @State private var motion = EntrySheetMotion(settled: RedrawFixture.current != nil)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                EntryScrimView(motion: motion, color: DS.Color.scrim, close: dismissKeep).ignoresSafeArea()
                VStack(alignment: .leading, spacing: .zero) {
                    RevealSheetHeader(title: title) { EmptyView() }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                            .onChanged { motion.drag($0) }
                            .onEnded { motion.release($0, reduced: reduced, onClose: keep) })
                    if let consequence {
                        Text(consequence).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, DS.Space.s20).padding(.bottom, DS.Space.s20)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: DS.Space.s12) { buttons }
                        VStack(spacing: DS.Space.s12) { buttons }
                    }
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.bottom, geo.safeAreaInsets.bottom)
                }
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous)
                        .fill(DS.Color.bg)
                }
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, dismissKeep)
                .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: keep))
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .ignoresSafeArea(.keyboard)
        .accessibilityIdentifier("discardSheet")
    }

    @ViewBuilder private var buttons: some View {
        Button(action: dismissKeep) {
            Text("继续改").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
                .dsPill(DS.Color.surface)
                .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
        .accessibilityIdentifier("discardKeep")
        Button(action: leave) {
            Text(leaveTitle).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.warnStrong)
                .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
                .dsPill(DS.Color.warnSoft)
                .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
        .accessibilityIdentifier("discardLeave")
    }

    private func dismissKeep() { motion.close(reduced: reduced, onClose: keep) }
}

/// 图标 (canvas C1-Plan-Icon, YHU-14 S1–S10), over 加固定收支 / 改固定收支's name tile: 自动 (the plan follows its
/// name: a matching brand or everyday cost, else its category's icon) or any icon in the catalog. The whole catalog
/// is one long list in sections, with chips that jump to a section; a search shows one flat list of hits.
/// 完成 hands back the choice, nil for 自动.
struct PlanIconSheet: View {
    let categoryIcon: DS.Icon
    let done: (String?) -> Void
    let close: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var motion = EntrySheetMotion(settled: RedrawFixture.current == .planIcon)
    @State private var query = ""
    @State private var choice: String?
    @State private var position = ScrollPosition(idType: String.self)
    /// How far the system keyboard reaches above the sheet's bottom edge.
    @State private var keyboard: CGFloat = .zero
    /// The browse list, built once: the icon the plan had when the sheet opened leads 常用 (right after 自动) and
    /// leaves its own section, so a pick never moves a tile mid-close.
    private let sections: [DSBrandCatalog.Section]

    init(categoryIcon: DS.Icon, selected: String?, done: @escaping (String?) -> Void, close: @escaping () -> Void) {
        self.categoryIcon = categoryIcon; self.done = done; self.close = close
        _choice = State(initialValue: selected)
        sections = Self.sections(leading: selected.flatMap { DSBrandCatalog.brand($0) != nil ? $0 : nil })
    }

    private static func sections(leading stored: String?) -> [DSBrandCatalog.Section] {
        guard let stored else { return DSBrandCatalog.sections }
        return DSBrandCatalog.sections.enumerated().map { index, section in
            let rest = section.slugs.filter { $0 != stored }
            return DSBrandCatalog.Section(id: section.id, title: section.title, slugs: index == 0 ? [stored] + rest : rest)
        }
    }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var columns: Int { typeSize.isAccessibilitySize ? RedrawSpec.planIconColumnsLarge : DSLayout.categoryRow }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                EntryScrimView(motion: motion, color: DS.Color.scrim, close: dismiss).ignoresSafeArea()
                VStack(spacing: .zero) {
                    RevealSheetHeader(title: "图标") { RevealSheetCloseButton(action: dismiss) }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                            .onChanged { motion.drag($0) }
                            .onEnded { motion.release($0, reduced: reduced, onClose: close) })
                    content
                }
                .frame(height: max(.zero, geo.size.height - RedrawSpec.planIconSheetTop), alignment: .top)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous)
                        .fill(DS.Color.bg).ignoresSafeArea(.container, edges: .bottom)
                }
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, dismiss)
                .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: close))
            }
        }
        // Spec K16: the sheet keeps its height while searching; the keyboard rises over the list's foot and
        // 完成 rides on it, so nothing behind the sheet shows.
        .ignoresSafeArea(.keyboard)
        .modifier(KeyboardCover(height: $keyboard))
        .accessibilityIdentifier("planIconSheet")
    }

    private var content: some View {
        VStack(spacing: .zero) {
            HStack(spacing: DS.Space.s8) {
                DSIconView(icon: .search, size: DS.Font.tTitle.size, color: DS.Color.ink3)
                DSInlineTextField(title: "搜索", text: $query, autoFocus: false, embedded: true).accessibilityIdentifier("planIconSearch")
            }
            .padding(.horizontal, DS.Space.s12).frame(minHeight: DS.Size.tapMin)
            .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
            .padding(.horizontal, DS.Space.s20)
            // While a search is typed the chips have nothing to jump to, so they step aside.
            if !searching { chips.padding(.top, DS.Space.s12) }
            list.padding(.top, DS.Space.s8)
            // The pick lands at once; the close spring only takes the sheet away.
            DSButton("完成") { done(choice); motion.close(reduced: reduced, onClose: close) }
                .accessibilityIdentifier("planIconDone")
                .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s12)
                .padding(.bottom, keyboard > .zero ? keyboard + DS.Space.s8 : .zero)
        }
        .padding(.top, DS.Space.s4)
    }

    /// The section the list's top edge is in: its chip reads as selected.
    private var current: String { position.viewID(type: String.self) ?? sections.first?.id ?? "" }

    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: DS.Space.s8) {
                    ForEach(sections) { section in
                        let on = current == section.id
                        Button { jump(to: section.id) } label: {
                            Text(section.title).dsText(DS.Font.tPill).fontWeight(on ? .semibold : .regular)
                                .foregroundStyle(on ? DS.Color.ink : DS.Color.ink3)
                                .padding(.horizontal, DS.Space.s12).frame(minHeight: DS.Size.pillH)
                                .background {
                                    if on { Capsule(style: .continuous).fill(DS.Color.selected).dsShadow(DS.Shadow.near) }
                                    else { Capsule(style: .continuous).fill(DS.Color.surface) }
                                }
                                .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                        }
                        .dsPressStyle()
                        .id(section.id)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("planIconSection_" + section.id)
                    }
                }
                .padding(.horizontal, DS.Space.s20)
            }
            .scrollIndicators(.hidden)
            // Scrolling the list walks the chip row along, so the lit chip never leaves the screen.
            .onChange(of: current) { _, id in
                withAnimation(DSMotion.animation(.control, reduceMotion: reduced)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private var list: some View {
        ScrollView {
            if searching {
                // One flat list of hits, 自动 first so the way back is always in reach; nothing found leaves 自动 alone.
                grid([nil] + DSBrandCatalog.search(query).map(Optional.some)).padding(.horizontal, DS.Space.s20)
            } else {
                LazyVStack(alignment: .leading, spacing: DS.Space.s20) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                        VStack(alignment: .leading, spacing: DS.Space.s8) {
                            Text(section.title).dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink3)
                                .accessibilityAddTraits(.isHeader)
                            grid((index == 0 ? [nil] : []) + section.slugs.map(Optional.some))
                        }
                        .id(section.id)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, DS.Space.s20)
            }
        }
        // Room past the edge rows for the selection ring, which the scroll view would clip.
        .contentMargins(.vertical, DS.Space.s8, for: .scrollContent)
        .scrollPosition($position, anchor: .top)
        .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
    }

    private func jump(to id: String) {
        withAnimation(DSMotion.animation(.scroll, reduceMotion: reduced)) { position.scrollTo(id: id, anchor: .top) }
    }

    /// Equal columns edge to edge, each tile centred in its own (canvas C1-Plan-Icon).
    private func grid(_ slugs: [String?]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: .zero), count: columns), spacing: SettingsSpec.cardInset) {
            ForEach(slugs, id: \.self) { slug in tile(slug) }
        }
    }

    private func tile(_ slug: String?) -> some View {
        let on = choice == slug
        let size = RedrawSpec.planIconTile, radius = RedrawSpec.planIconTile * SettingsSpec.tileRadius
        return Button { choice = slug } label: {
            Group {
                if let slug { DSBrandTile(name: slug, slug: slug, size: size) }
                else {
                    DSIconView(icon: categoryIcon, size: RedrawSpec.planIconAutoGlyph, color: DS.Color.ink2)
                        .frame(width: size, height: size)
                        .background(DS.Color.surface, in: .rect(cornerRadius: radius, style: .continuous))
                }
            }
            .overlay {
                if on {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).inset(by: -DS.Size.segmentedInset)
                        .stroke(DS.Color.accent, lineWidth: SettingsSpec.markGap)
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.hairline)
                }
            }
        }
        .dsPressStyle()
        .accessibilityLabel(slug.flatMap { BrandIcons.icon($0)?.shortName } ?? "自动")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("planIcon_" + (slug ?? "auto"))
    }

    private func dismiss() { motion.close(reduced: reduced, onClose: close) }
}

/// Which account: a half sheet listing the usable accounts, the chosen one ticked. Shared by 加固定收支 (从哪付 /
/// 收到哪里) and 拍小票's account pill.
struct AccountListSheet: View {
    let title: String?
    let accounts: [Account]
    let selected: UUID?
    /// A top row that picks no account (固定收支's 不指定); `nil` leaves it out.
    var unassigned: String? = nil
    let pick: (UUID?) -> Void
    let close: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @State private var motion = EntrySheetMotion(settled: false)

    private struct Choice: Identifiable { let id: UUID?; let icon: DS.Icon?; let name: String }
    private var choices: [Choice] {
        (unassigned.map { [Choice(id: nil, icon: nil, name: $0)] } ?? []) + accounts.map { Choice(id: $0.id, icon: $0.kind.icon, name: $0.name) }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                EntryScrimView(motion: motion, color: DS.Color.scrim, close: dismiss).ignoresSafeArea()
                VStack(spacing: .zero) {
                    Group {
                        if let title { RevealSheetHeader(title: title) { EmptyView() } } else { EntryGrabber().padding(.bottom, DS.Space.s12) }
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                        .onChanged { motion.drag($0) }
                        .onEnded { motion.release($0, reduced: reduced, onClose: close) })
                    ViewThatFits(in: .vertical) {
                        list
                        ScrollView { list }.scrollIndicators(.hidden)
                    }
                    .padding(.bottom, geo.safeAreaInsets.bottom)
                }
                // Painted on the list's own height: the frame below takes all the height offered.
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous)
                        .fill(DS.Color.bg)
                }
                .frame(maxHeight: geo.size.height, alignment: .bottom)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, dismiss)
                .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: close))
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .ignoresSafeArea(.keyboard)
        .accessibilityIdentifier("accountListSheet")
    }

    private var list: some View {
        VStack(spacing: .zero) {
            let choices = choices
            ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                Button { motion.close(reduced: reduced) { pick(choice.id); close() } } label: {
                    HStack(spacing: DS.Space.s12) {
                        if let icon = choice.icon { DSIconView(icon: icon, size: DS.Size.icon, color: DS.Color.ink3) }
                        Text(choice.name).dsText(DS.Font.tBody).foregroundStyle(choice.id == nil ? DS.Color.ink2 : DS.Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: DS.Space.s8)
                        if choice.id == selected { DSIconView(icon: .done, size: DS.Size.icon, color: DS.Color.accent) }
                    }
                    .padding(.horizontal, DS.Space.s16)
                    .frame(minHeight: DS.Size.rowBill)
                    .contentShape(Rectangle())
                }
                .dsPressStyle()
                .overlay(alignment: .bottom) {
                    if index < choices.count - 1 { DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16) }
                }
                .accessibilityAddTraits(choice.id == selected ? .isSelected : [])
                .accessibilityIdentifier("accountListRow_" + choice.name)
            }
        }
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .padding(.horizontal, DS.Space.s16)
    }

    private func dismiss() { motion.close(reduced: reduced, onClose: close) }
}

/// The same bottom confirm as `RevealDiscardSheet`, with the choices a step offers (停掉 / 恢复 / 删除) stacked over 取消.
/// A choice runs its action and its host takes the sheet away; 取消, the scrim and a drag close it with the spring.
struct RevealChoiceSheet: View {
    struct Choice: Identifiable {
        let title: String
        var warn = false
        var identifier: String
        let action: () -> Void
        var id: String { identifier }
    }

    let title: String
    var consequence: String? = nil
    let choices: [Choice]
    var identifier = "choiceSheet"
    let cancel: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @State private var motion = EntrySheetMotion(settled: RedrawFixture.current != nil)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                EntryScrimView(motion: motion, color: DS.Color.scrim, close: dismiss).ignoresSafeArea()
                VStack(alignment: .leading, spacing: .zero) {
                    RevealSheetHeader(title: title) { EmptyView() }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                            .onChanged { motion.drag($0) }
                            .onEnded { motion.release($0, reduced: reduced, onClose: cancel) })
                    if let consequence {
                        Text(consequence).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, DS.Space.s20).padding(.bottom, DS.Space.s20)
                    }
                    VStack(spacing: DS.Space.s12) {
                        ForEach(choices) { choice in
                            pill(choice.title, ink: choice.warn ? DS.Color.warnStrong : DS.Color.ink,
                                 fill: choice.warn ? DS.Color.warnSoft : DS.Color.surface, action: choice.action)
                                .accessibilityIdentifier(choice.identifier)
                        }
                        pill("取消", ink: DS.Color.ink2, fill: .clear, action: dismiss)
                            .accessibilityIdentifier(identifier + "Cancel")
                    }
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.bottom, geo.safeAreaInsets.bottom)
                }
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous)
                        .fill(DS.Color.bg)
                }
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, dismiss)
                .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: cancel))
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .ignoresSafeArea(.keyboard)
        .accessibilityIdentifier(identifier)
    }

    private func pill(_ title: String, ink: Color, fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).dsText(DS.Font.tTitle).foregroundStyle(ink)
                .lineLimit(2).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
                .dsPill(fill)
                .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
    }

    private func dismiss() { motion.close(reduced: reduced, onClose: cancel) }
}
