import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// One home deletion that can still come back: its own ID, what it deleted and when its bar goes.
/// 撤销 restores exactly these entries, whatever else changed since.
struct BillUndoNotice: Identifiable, Equatable {
    let id = UUID()
    let label: String
    let entryIDs: Set<UUID>
    let deletedAt: Date
    /// Wall-clock end of the 4-second bar. Entering the background clears it immediately.
    let deadline: Date

    /// Still undoable: before its deadline, or any time while VoiceOver is on (it waits for the next action).
    @MainActor var isLive: Bool { deadline > Date() || AccessibilityRuntime.voiceOverRunning }
}

enum AccessibilityRuntime {
    @MainActor static var voiceOverRunning: Bool {
        #if os(iOS)
        UIAccessibility.isVoiceOverRunning
        #elseif os(macOS)
        NSWorkspace.shared.isVoiceOverEnabled
        #else
        false
        #endif
    }
}

/// What the long-press menu lifts: the row's look and where it sits on screen.
struct BillMenuRequest: Equatable {
    let entryID: UUID
    let frame: CGRect
    let icon: DS.Icon
    let name: String
    let amount: String
    let detail: String?
    let amountColor: Color
    /// 多选 only where its checks can show: not in search results.
    var allowsSelection = true
}

enum BillMenuAction { case edit, duplicate, recategorize }

extension Entry {
    /// 改分类 only for a bill that has its own category: not a 转账, not a refund tied to another bill.
    /// The floating card, the long-press menu and VoiceOver all ask this.
    var canRecategorize: Bool { !nature.paired && relatedEntryID == nil }
}

extension AppStore {
    func dismissToastsOnBackground() {
        selection.end()
        navigation.toast = nil
        navigation.warning = nil
        navigation.billUndo = nil
        navigation.billUndoExpiry?.cancel()
        navigation.billUndoExpiry = nil
        navigation.unsortedUndo = nil
        navigation.unsortedUndoRestoration = nil
        entry.saveToastTask?.cancel()
        entry.saveToastTask = nil
        entry.pendingSaveToast = nil
    }

    func perform(_ action: BillMenuAction, on entry: Entry) {
        switch action {
        case .edit: openBillEditor(entry)
        case .duplicate: openEntrySheet(QuickEntryPrefill(copying: entry, date: ledger.financialNow))
        case .recategorize: openBillEditor(entry, categoryOnly: true)
        }
    }

    /// One path for every bill deletion on home: swipe, long-press menu and the floating card.
    /// The shared undo toast names what went, so 撤销 says what it brings back.
    @discardableResult func deleteBill(_ entry: Entry) -> Bool {
        let label = "已删除 " + entry.displayTitle + " " + HomeDisplay.billAmount(entry, hidden: ledger.preferences.hideAmounts)
        let at = ledger.financialNow
        var deleted: Set<UUID> = []
        guard update("删除", recordUndo: false, { deleted = try EntryRecovery.delete(entry.id, from: &$0, now: at) }) else { return false }
        ledger.clearUndo(); navigation.unsortedUndo = nil; navigation.toast = nil
        let notice = BillUndoNotice(label: label, entryIDs: deleted, deletedAt: at, deadline: Date().addingTimeInterval(HomeSpec.undoBarSeconds))
        navigation.billUndo = notice
        scheduleBillUndoExpiry(notice)
        return true
    }

    /// The deadline is the store's, not the bar's: a bar hidden behind a sheet, or ⌘Z, cannot undo late.
    func scheduleBillUndoExpiry(_ notice: BillUndoNotice) {
        navigation.billUndoExpiry?.cancel()
        navigation.billUndoExpiry = Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(max(0.05, notice.deadline.timeIntervalSinceNow)))
                guard !Task.isCancelled, let self, self.navigation.billUndo?.id == notice.id else { return }
                if !notice.isLive { self.navigation.billUndo = nil; return }
                // VoiceOver keeps it until the next action; look again shortly.
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// 撤销 on one deletion's bar: brings back only that deletion, only while it is live.
    /// A locked or busy ledger keeps the bar; it goes once the bills are back, or once they cannot come back.
    func undoBillDeletion(_ id: UUID) {
        guard let notice = navigation.billUndo, notice.id == id else { return }
        guard notice.isLive else { navigation.billUndo = nil; return }
        guard canEditLedger() else { return }
        var probe = ledger.current
        guard (try? EntryRecovery.undoDelete(notice.entryIDs, deletedAt: notice.deletedAt, in: &probe)) != nil else {
            navigation.billUndo = nil   // already back, e.g. from 最近删除: no error, the bar just goes
            return
        }
        if update("撤销", recordUndo: false, entryMotion: false, {
            try EntryRecovery.undoDelete(notice.entryIDs, deletedAt: notice.deletedAt, in: &$0)
        }) {
            navigation.billUndo = nil
            navigation.billUndoExpiry?.cancel()
            // The receipt carries no undo of its own; an older snapshot would delete these bills again.
            ledger.clearUndo()
            entry.undoTrigger &+= 1
            navigation.toast = "已撤销"
        }
    }
}

/// The long-press menu, above every page and the tab bar.
struct BillActionOverlays: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content
            .overlay {
                if !store.ledger.locked, let request = store.navigation.billMenu,
                   let entry = store.ledger.current.activeEntries.first(where: { $0.id == request.entryID }) {
                    HomeBillMenuOverlay(request: request, entry: entry, close: { store.navigation.billMenu = nil })
                        .id(request.entryID)
                }
            }
    }
}

/// Canvas Main.dc.html 长按菜单: the row lifts onto the scrim, the menu hangs under it.
struct HomeBillMenuOverlay: View {
    let request: BillMenuRequest
    let entry: Entry
    let close: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @State private var shown = false
    /// The menu as laid out: rows grow with large type, so its place is measured, not counted.
    @State private var measuredMenu: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            // The lifted row is as tall as the row it lifts (taller with large type).
            let rowHeight = request.frame.height > 0 ? request.frame.height : HomeSpec.menuCardHeight
            let card = CGRect(x: DS.Space.s16, y: request.frame.midY - origin.y - rowHeight / 2,
                              width: geo.size.width - DS.Space.s16 * 2, height: rowHeight)
            let menuHeight = measuredMenu ?? DS.Size.rowSub * CGFloat(itemCount)
            let top = geo.safeAreaInsets.top, bottom = geo.size.height - geo.safeAreaInsets.bottom
            let below = card.maxY + HomeSpec.menuGap + menuHeight <= bottom
            let preferred = below ? card.maxY + HomeSpec.menuGap : card.minY - HomeSpec.menuGap - menuHeight
            // Never under the status bar or the Home indicator.
            let menuY = min(max(preferred, top), max(top, bottom - menuHeight))
            ZStack(alignment: .topLeading) {
                DS.Color.scrim.opacity(shown ? 1 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { dismiss() }
                    .accessibilityHidden(true)
                lifted
                    .frame(width: card.width, height: card.height)
                    .scaleEffect(shown && !reduced ? HomeSpec.menuLift : 1)
                    .offset(x: card.minX, y: card.minY)
                menu
                    .scaleEffect(shown || reduced ? 1 : HomeSpec.menuScale,
                                 anchor: below ? .topLeading : .bottomLeading)
                    // Placed only once measured, so large type never shows it on the wrong side first.
                    .opacity(shown && measuredMenu != nil ? 1 : 0)
                    .offset(x: card.minX, y: menuY)
            }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { dismiss() }
        .sensoryFeedback(.impact(weight: .light), trigger: shown) { _, new in new }
        .onAppear { withAnimation(DSMotion.animation(.menu, reduceMotion: reduced, property: .opacity)) { shown = true } }
    }

    private var itemCount: Int { 3 + (entry.canRecategorize ? 1 : 0) + (request.allowsSelection ? 1 : 0) }

    private var lifted: some View {
        DSListRow(icon: request.icon, name: request.name, amount: request.amount, detail: request.detail,
                  separator: false, amountColor: request.amountColor)
            .padding(.horizontal, DS.Space.s16)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .dsShadow(DS.Shadow.float)
            .accessibilityHidden(true)
    }

    private var menu: some View {
        VStack(spacing: .zero) {
            item("编辑", icon: .edit) { store.perform(.edit, on: entry) }
            item("再记一笔", icon: .duplicate) { store.perform(.duplicate, on: entry) }
            if entry.canRecategorize {
                item("改分类", icon: .recategorize) { store.perform(.recategorize, on: entry) }
            }
            if request.allowsSelection {
            item("多选", icon: .checkboxOff) {
                withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) { store.beginBillSelection(with: entry.id) }
            }
            }
            item("删除", icon: .delete, tint: DS.Color.warnStrong, separator: false) { store.deleteBill(entry) }
        }
        .frame(width: DS.Size.menuW)
        .fixedSize(horizontal: false, vertical: true)
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .dsShadow(DS.Shadow.float)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredMenu = $0 }
    }

    private func item(_ title: String, icon: DS.Icon, tint: Color = DS.Color.ink, separator: Bool = true,
                      action: @escaping () -> Void) -> some View {
        Button {
            close()
            action()
        } label: {
            HStack(spacing: DS.Space.s12) {
                Text(title).dsText(DS.Font.tLabel).foregroundStyle(tint).dsFillWidth()
                icon.view(size: DS.Size.brandTile, color: tint)
            }
            .padding(.horizontal, DS.Space.s16)
            .frame(minHeight: DS.Size.rowSub)
            .overlay(alignment: .bottom) {
                if separator {
                    DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16)
                }
            }
            .contentShape(Rectangle())
        }.dsPressStyle().accessibilityIdentifier("billMenu_" + title)
    }

    private func dismiss() {
        withAnimation(DSMotion.animation(.menu, reduceMotion: reduced, property: .opacity),
                      completionCriteria: .logicallyComplete) { shown = false } completion: { close() }
    }
}

/// The bill row's press: 0.97 while down, and holding 0.45 s opens the menu.
/// A press, not an extra gesture, so the List's swipe and scroll still own the drag.
struct BillRowPressStyle: ButtonStyle {
    let onHold: () -> Void
    var onPress: (Bool) -> Void = { _ in }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(DSPressEffect(pressed: configuration.isPressed))
            .onChange(of: configuration.isPressed) { _, pressed in onPress(pressed) }
            .task(id: configuration.isPressed) {
                guard configuration.isPressed else { return }
                do { try await Task.sleep(for: .seconds(HomeSpec.longPress)) } catch { return }
                onHold()
            }
    }
}

/// A bill row's tap and long press. Whether this press already opened the menu lives here,
/// per row, so a long press never re-renders the page.
struct HomeBillButton<Label: View>: View {
    let onTap: () -> Void
    let onHold: () -> Void
    /// Off while picking bills: a long press is then just a slow tap and toggles the row.
    var holds = true
    @ViewBuilder let label: () -> Label
    @State private var held = false
    @State private var release: Task<Void, Never>?

    var body: some View {
        Button {
            // The release of a long press already opened the menu; it is not a tap.
            if held { held = false } else { onTap() }
        } label: { label() }
        .buttonStyle(BillRowPressStyle(onHold: {
            guard holds else { return }
            held = true
            onHold()
        }, onPress: { pressed in
            release?.cancel()
            if pressed { held = false; return }
            // A press that slid off or became a scroll never fires the tap: forget the hold.
            release = Task { @MainActor in
                try? await Task.sleep(for: .seconds(HomeSpec.holdRelease))
                if !Task.isCancelled { held = false }
            }
        }))
    }
}

/// Row frames for the long-press menu, written without invalidating the list.
final class BillRowFrames {
    var frames: [UUID: CGRect] = [:]
}

extension DS.Icon {
    @MainActor private static var templates: [String: Image] = [:]

    /// Swipe actions only draw `Image`; render the shared path once per icon, size and scale as a template.
    @MainActor func templateImage(size: CGFloat, scale: CGFloat) -> Image {
        let key = "\(rawValue)@\(size)x\(scale)"
        if let cached = Self.templates[key] { return cached }
        let renderer = ImageRenderer(content: DSIconView(icon: self, size: size, color: .black))
        renderer.scale = scale
        guard let cgImage = renderer.cgImage else { return Image(size: CGSize(width: size, height: size)) { _ in } }
        let image = Image(decorative: cgImage, scale: scale).renderingMode(.template)
        Self.templates[key] = image
        return image
    }
}
