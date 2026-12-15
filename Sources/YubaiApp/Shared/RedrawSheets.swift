import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// The sheets' title row: grabber, then the title at 20 and an optional trailing control. canvas C1-Plan / C1-Receipt
struct BottomSheetHeader<Trailing: View>: View {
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
struct BottomSheetCloseButton: View {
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

/// A bottom confirm over a page (拍小票's 重拍？ and 去设置 with changes): one consequence line, 继续改 and the
/// warning choice.
struct BottomConfirmSheet: View {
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
                    BottomSheetHeader(title: title) { EmptyView() }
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
                    BottomSheetHeader(title: "图标") { BottomSheetCloseButton(action: dismiss) }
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
                        if let title { BottomSheetHeader(title: title) { EmptyView() } } else { EntryGrabber().padding(.bottom, DS.Space.s12) }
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

/// The same bottom confirm as `BottomConfirmSheet`, with the choices a step offers (停掉 / 恢复 / 删除) stacked over 取消.
/// A choice runs its action and its host takes the sheet away; 取消, the scrim and a drag close it with the spring.
struct BottomChoiceSheet: View {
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
                    BottomSheetHeader(title: title) { EmptyView() }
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
