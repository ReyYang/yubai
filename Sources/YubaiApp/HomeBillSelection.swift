import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Canvas Q-Select / Q-Select-Cat / Q-Day: 多选、整批改分类和删除，以及点日期头补记那天。
extension AppStore {
    /// 长按菜单的「多选」：长按的那笔已选中。
    func beginBillSelection(with id: UUID) {
        navigation.billMenu = nil
        selection.begin(with: id)
    }

    /// The selection, as bills that are still there. Looked up by ID, never by scanning the ledger.
    var selectedBillIDs: Set<UUID> {
        let byID = ledger.entriesByID
        return selection.ids.filter { byID[$0]?.deletedAt == nil }
    }

    /// Whether the picked bills can take one category together, and which way. The core rule, run on the picked bills only.
    func selectionEditDirection(for ids: Set<UUID>) -> LedgerOperations.CategoryEditDirection? {
        guard !ids.isEmpty else { return nil }
        let byID = ledger.entriesByID
        var picked = Ledger()
        picked.entries = ids.compactMap { byID[$0] }
        return LedgerOperations.categoryEditDirection(for: ids, in: picked)
    }

    /// 删除：每笔走单笔删除（连带的退款、AA 一起处理），整批一次撤销。不弹确认框，靠撤销条。
    func deleteSelectedBills() {
        let ids = selectedBillIDs
        guard !ids.isEmpty else { return }
        let at = ledger.financialNow
        var deleted: Set<UUID> = []
        guard update("删除", recordUndo: false, { deleted = try EntryRecovery.delete(ids, from: &$0, now: at) }) else { return }
        ledger.clearUndo(); navigation.unsortedUndo = nil; navigation.toast = nil
        selection.end()
        let notice = BillUndoNotice(label: "删了 \(ids.count) 笔", entryIDs: deleted, deletedAt: at,
                                    deadline: Date().addingTimeInterval(HomeSpec.undoBarSeconds))
        navigation.billUndo = notice
        scheduleBillUndoExpiry(notice)
    }

    /// 改分类：每笔走单笔改分类的同一个函数（记商户分类记忆），整批一次撤销。
    func recategorizeSelectedBills(to category: String) {
        let ids = selectedBillIDs
        guard selectionEditDirection(for: ids) != nil else { return }
        let choice = CategoryAssignment(category: category, subcategory: nil)
        guard update("改分类", showToast: false, {
            try CategoryModel.confirm(choice, entryIDs: ids, in: &$0)
        }) else { return }
        selection.end()
        navigation.billUndo = nil
        navigation.toast = "改了 \(ids.count) 笔 · " + category
        // Q-Spec: the 撤销 bar lasts 4 seconds, like a deletion's.
        navigation.toastDeadline = Date().addingTimeInterval(HomeSpec.undoBarSeconds)
    }

    /// 点日期头：在这天记一笔，时间取现在的时分。
    func openEntry(on day: Date) {
        let now = ledger.financialNow
        let time = Dates.calendar.dateComponents([.hour, .minute], from: now)
        let date = Dates.calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day) ?? day
        entry.homeEntrySession = true
        requestCaptureSheet(.prefilledEntry(QuickEntryPrefill(category: nil, amount: nil, purpose: nil,
                                                              accountID: entry.lastEntryAccountID, date: date)))
    }
}

/// Canvas Q-Select 顶栏：「取消」和「已选 N 笔 / 选择账单」，替换首页右上角的设置。
struct HomeSelectionTopBar: View {
    let selection: BillSelectionState
    @Environment(\.dsReduceMotion) private var reduced
    /// VoiceOver lands here when picking begins, so it hears what changed.
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        let _ = HomeRenderCounts.increment("selectionTopBar")
        let count = selection.ids.count
        ZStack {
            Text(count == 0 ? "选择账单" : "已选 \(count) 笔")
                .dsText(DS.Font.tTitle).monospacedDigit().foregroundStyle(DS.Color.ink)
                .contentTransition(reduced ? .identity : .numericText())
                .animation(DSMotion.animation(.number, reduceMotion: reduced), value: count)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .padding(.horizontal, HomeSpec.selectionNavWing)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier("billSelectionTitle")
            HStack {
                Button {
                    withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { selection.end() }
                } label: {
                    Text("取消").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.accentInk)
                        .padding(.horizontal, DS.Space.s12)
                        .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.dsPressStyle().accessibilityIdentifier("billSelectionCancel")
                Spacer(minLength: .zero)
            }.padding(.horizontal, DS.Space.s8)
        }.frame(minHeight: DS.Size.tapMin)
            .accessibilityElement(children: .contain).accessibilityIdentifier("rootHeaderRegion")
            .onAppear { if AccessibilityRuntime.voiceOverRunning { titleFocused = true } }
    }
}

/// Canvas Q-Select 勾框：24 圆，未选 1.5 chevron 色描边；选中 ink 实心白勾，snappy 从 0.92 到 1。
struct HomeSelectionCheck: View {
    let id: UUID
    let selection: BillSelectionState
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        let _ = HomeRenderCounts.increment("selectionCheck")
        let on = selection.ids.contains(id)
        ZStack {
            Circle().strokeBorder(DS.Color.chevron, lineWidth: DS.Stroke.focus).opacity(on ? 0 : 1)
            Circle().fill(DS.Color.ink).opacity(on ? 1 : 0)
            DS.Icon.done.view(size: HomeSpec.selectionTick, color: DS.Color.bg).opacity(on ? 1 : 0)
        }
        .frame(width: HomeSpec.selectionCheck, height: HomeSpec.selectionCheck)
        .scaleEffect(on || reduced ? 1 : HomeSpec.selectionCheckScale)
        .animation(DSMotion.animation(.control, reduceMotion: reduced, property: .opacity), value: on)
        .frame(width: HomeSpec.selectionColumn, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// The row's ground while it is picked: surface, edge to edge.
struct HomeSelectionRowBackground: View {
    let id: UUID
    let selection: BillSelectionState
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        (selection.active && selection.ids.contains(id) ? DS.Color.surface : DS.Color.bg)
            .animation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity),
                       value: selection.ids.contains(id))
    }
}

/// Reads the row's picked state for VoiceOver without re-rendering the row. Always on the row, so picking
/// begins and ends without rebuilding it; off picking, `on` is false.
struct HomeSelectionTraits: ViewModifier {
    let id: UUID
    let selection: BillSelectionState

    func body(content: Content) -> some View {
        let on = selection.active && selection.ids.contains(id)
        // VoiceOver reads the trait as 已选, after the row's own label.
        content.accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Canvas Q-Select 底栏：92 高，「改分类」「删除」两个 48 高胶囊，间距 12。AX1 起上下排。
struct HomeSelectionActionBar: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picking = false
    var onHeight: (CGFloat) -> Void = { _ in }

    var body: some View {
        let _ = HomeRenderCounts.increment("selectionBar")
        let ids = store.selectedBillIDs
        let direction = store.selectionEditDirection(for: ids)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: DS.Space.s12)) : AnyLayout(HStackLayout(spacing: DS.Space.s12))
        layout {
            action("改分类", icon: .recategorize, tint: DS.Color.ink, enabled: direction != nil, identifier: "billSelectionRecategorize") {
                picking = true
            }
            action("删除", icon: .delete, tint: DS.Color.warnInk, enabled: !ids.isEmpty, identifier: "billSelectionDelete") {
                withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { store.deleteSelectedBills() }
            }
        }
        .padding(.horizontal, DS.Space.s20)
        .padding(.top, HomeSpec.selectionBarTop)
        .frame(maxWidth: .infinity, minHeight: HomeSpec.selectionBarHeight, alignment: .top)
        .background(alignment: .top) {
            DS.Color.bg.ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("billSelectionBar")
        // The list's bottom margin and the drag's visible range follow this bar, which grows with large type.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
        .dsSheet(isPresented: $picking) {
            if let direction {
                HomeSelectionCategorySheet(count: ids.count, income: direction == .inflow) { name in
                    picking = false
                    withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { store.recategorizeSelectedBills(to: name) }
                }
            }
        }
    }

    private func action(_ title: String, icon: DS.Icon, tint: Color, enabled: Bool, identifier: String,
                        perform: @escaping () -> Void) -> some View {
        let color = enabled ? tint : DS.Color.chevron
        return Button(action: perform) {
            HStack(spacing: HomeSpec.gap6) {
                icon.view(size: HomeSpec.selectionActionIcon, color: color)
                Text(title).dsText(DS.Font.tLabelStrong).foregroundStyle(color).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: DS.Size.ctaH)
            .background(DS.Color.surface, in: Capsule(style: .continuous))
            .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
        .disabled(!enabled)
        .animation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity), value: enabled)
        .accessibilityIdentifier(identifier)
    }
}

/// Canvas Q-Select-Cat「改成 · N 笔」：只列选中项那个方向的分类，点一个就改。
struct HomeSelectionCategorySheet: View {
    let count: Int
    let income: Bool
    let pick: (String) -> Void
    @Environment(AppStore.self) private var store

    var body: some View {
        let categories = store.ledger.current.orderedCategories(income: income)
        DSSheet(title: "改成 · \(count) 笔") {
            // Large type or many categories: the grid scrolls to its last row.
            ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: .zero, alignment: .top), count: DSLayout.categoryRow),
                      spacing: DS.Space.s16) {
                ForEach(categories) { category in
                    Button { pick(category.name) } label: {
                        VStack(spacing: HomeSpec.gap6) {
                            category.entryIcon.view(size: HomeSpec.selectionCategoryIcon, color: DS.Color.ink2)
                                .frame(width: DS.Size.catCircle, height: DS.Size.catCircle)
                                .dsPill(DS.Color.surface)
                            Text(category.name).dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink2)
                                .lineLimit(2).multilineTextAlignment(.center)
                                .minimumScaleFactor(HomeSpec.numberMinimumScale)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .dsPressStyle()
                    .accessibilityLabel(category.name)
                    .accessibilityIdentifier("billSelectionCategory_" + category.name)
                }
            }
            .padding(.bottom, DS.Space.s20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
    }
}

/// Canvas Q-Spec 手势 · 多选：沿勾框那一列上下拖可以连选（像照片 App）。起手 10pt 竖向位移，拖动时列表不滚，
/// 到上下边缘自动滚。拖过的那段行取起手那一行的反面，段外的行回到起手时的样子。
/// The anchor is a bill ID: if the list reorders or that bill goes, this drag stops and the picks go back.
/// Only `edge` is observed (it starts and stops the auto-scroll); the rest changes per frame without a redraw.
@MainActor @Observable final class HomeSelectionDrag {
    private(set) var edge = 0
    @ObservationIgnored var listFrame: CGRect = .zero
    /// What the bottom bar covers of the list.
    @ObservationIgnored var bottomInset: CGFloat = 0
    @ObservationIgnored private var order: [UUID] = []
    @ObservationIgnored private var orderVersion = 0
    @ObservationIgnored private var frames = BillRowFrames()
    @ObservationIgnored private weak var selection: BillSelectionState?
    @ObservationIgnored private var anchor: (id: UUID, version: Int, adding: Bool, base: Set<UUID>)?
    @ObservationIgnored private var lastY: CGFloat = 0
    @ObservationIgnored private var lastIndex: Int?

    /// Called from the list's body: the rows in screen order and where they are.
    func prepare(order: [UUID], frames: BillRowFrames, selection: BillSelectionState?) {
        if order != self.order {
            self.order = order
            orderVersion &+= 1
        }
        self.frames = frames
        self.selection = selection
    }

    var gesture: some Gesture {
        DragGesture(minimumDistance: HomeSpec.selectionDragStart, coordinateSpace: .global)
            .onChanged { [weak self] value in self?.update(start: value.startLocation, y: value.location.y) }
            .onEnded { [weak self] _ in self?.end() }
    }

    /// The part of the list a finger can see: not under the bottom bar.
    private var visibleFrame: CGRect {
        var frame = listFrame
        frame.size.height = max(0, frame.height - bottomInset)
        return frame
    }

    private func update(start: CGPoint, y: CGFloat) {
        guard let selection, selection.active else { return }
        if anchor == nil {
            guard let index = index(at: start.y) else { return }
            let id = order[index]
            anchor = (id, orderVersion, !selection.ids.contains(id), selection.ids)
        }
        lastY = y
        reapply()
        let band = HomeSpec.selectionEdge
        let visible = visibleFrame
        let next = y > visible.maxY - band ? 1 : y < visible.minY + band ? -1 : 0
        if anchor != nil, next != edge { edge = next }
    }

    /// Paints the range from the anchor row to the row under the finger.
    func reapply() {
        guard let anchor, let selection else { return }
        guard anchor.version == orderVersion, let start = order.firstIndex(of: anchor.id) else {
            selection.replace(with: anchor.base)
            end()
            return
        }
        let current = min(index(at: lastY) ?? lastIndex ?? start, order.count - 1)
        lastIndex = current
        var next = anchor.base
        for id in order[min(start, current)...max(start, current)] {
            if anchor.adding { next.insert(id) } else { next.remove(id) }
        }
        selection.replace(with: next)
    }

    /// The row just past the visible ones in the direction of the edge, if the finger is still there.
    func nextScrollTarget() -> UUID? {
        guard edge != 0, anchor != nil else { return nil }
        let visible = visibleFrame
        let shown = order.indices.filter { frames.frames[order[$0]].map { $0.intersects(visible) } == true }
        guard let bound = edge > 0 ? shown.max() : shown.min() else { return nil }
        let target = bound + edge
        return order.indices.contains(target) ? order[target] : nil
    }

    private func end() {
        anchor = nil
        lastIndex = nil
        if edge != 0 { edge = 0 }
    }

    /// The visible row under a screen height; rows that scrolled away keep stale frames, so only visible ones count.
    private func index(at y: CGFloat) -> Int? {
        let visible = visibleFrame
        return order.indices.first { index in
            guard let frame = frames.frames[order[index]], frame.intersects(visible) else { return false }
            return frame.minY <= y && y < frame.maxY
        }
    }
}

/// Canvas Q-Day 日期头：普通点按，按下整行换 surface 底（snappy）；打开记一笔并预填那天。
struct HomeDayHeaderButton: View {
    let header: DSDayHeader
    let label: String
    /// The first line is 32 high; its tap area takes 问余白's bottom gap above and a little below to reach 44.
    var first = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            header.padding(.horizontal, DS.Space.s20)
                .padding(.top, first ? DS.Space.s8 : .zero)
                .padding(.bottom, first ? HomeSpec.dayHeaderHitBottom : .zero)
                .contentShape(Rectangle())
        }
        .buttonStyle(HomeDayHeaderStyle())
        .accessibilityLabel(label)
        .accessibilityHint("在这天记一笔")
        .accessibilityAddTraits(.isHeader)
    }
}

private struct HomeDayHeaderStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(HomeDayHeaderPress(pressed: configuration.isPressed))
    }
}

private struct HomeDayHeaderPress: ViewModifier {
    let pressed: Bool
    @Environment(\.dsReduceMotion) private var reduced

    func body(content: Content) -> some View {
        content.background(pressed ? DS.Color.surface : DS.Color.bg)
            .animation(DSMotion.animation(.press, reduceMotion: reduced, property: .opacity), value: pressed)
    }
}
