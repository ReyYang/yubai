import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Where 恢复版本 was opened from: it decides the confirm sheet's one consequence line.
enum RecoveryVersionsEntry {
    /// 账本读不出来: the unreadable file is kept.
    case unreadable
    /// 设置 or 存储空间: the current ledger is saved first.
    case settings

    var consequence: String {
        self == .unreadable ? "读不出来的那份原文件会留着。" : "现在的账本会先存一份。"
    }
}

enum RecoveryVersionsText {
    /// 「导入整理前」; a reason that already says when (恢复前, 附件拆分前, 升级前版本) reads as is.
    static func operation(_ recovery: Recovery) -> String {
        let reason = recovery.reason
        return reason.hasSuffix("前") || reason.hasSuffix("版本") ? reason : reason + "前"
    }

    static func time(_ date: Date) -> String {
        let parts = Dates.calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// 今天 / 昨天 / 11月28日.
    static func day(_ date: Date, now: Date) -> String {
        let calendar = Dates.calendar
        if calendar.isDate(date, inSameDayAs: now) { return "今天" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "昨天" }
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)月\(parts.day ?? 0)日"
    }

    /// VoiceOver: 「今天 11 点 05 分，导入整理前」.
    static func spoken(_ recovery: Recovery, now: Date) -> String {
        let parts = Dates.calendar.dateComponents([.hour, .minute], from: recovery.date)
        return day(recovery.date, now: now) + " \(parts.hour ?? 0) 点 " + String(format: "%02d", parts.minute ?? 0) + " 分，" + operation(recovery)
    }

    /// 「恢复到今天 11:05？」
    static func confirmTitle(_ recovery: Recovery, now: Date) -> String {
        "恢复到" + day(recovery.date, now: now) + " " + time(recovery.date) + "？"
    }
}

/// 恢复版本 (canvas C1-Versions / -Confirm / -Restoring / -AX): the kept versions by day; a tap asks once, then
/// restores and goes home.
/// 恢复版本's confirm sheet state. The sheet is hosted by the page, or by the root when no page is up.
struct VersionRestoreState {
    let recovery: Recovery
    var restoring = false
    /// The sheet has started to leave. Set at once, so a lock that takes the view down mid-close (and its
    /// completion with it) does not bring the sheet back after unlock.
    var closing = false
    /// Why the last try did not work: shown in place of the consequence line, with 再试一次.
    var failure: String?
}

struct RecoveryVersionsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var recoveries: [Recovery] = []

    var body: some View {
        let now = store.ledger.financialNow
        let asking = store.navigation.versionRestore != nil
        let groups = Dictionary(grouping: recoveries) { Dates.calendar.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }
        VStack(spacing: .zero) {
            // The bar's title keeps its size at accessibility sizes, as the rows grow (canvas C1-Versions-AX).
            OverviewNavigationBar(title: "恢复版本").dynamicTypeSize(...DynamicTypeSize.large)
            ScrollView {
                VStack(alignment: .leading, spacing: .zero) {
                    ForEach(groups, id: \.key) { day, rows in
                        Text(RecoveryVersionsText.day(day, now: now))
                            .dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink2)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, DS.Space.s20)
                            .padding(.top, DS.Space.s16)
                            .padding(.bottom, RedrawSpec.versionsHeaderBottom)
                        VStack(spacing: .zero) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, recovery in
                                row(recovery, now: now, separator: index < rows.count - 1)
                            }
                        }
                        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
                        .padding(.horizontal, DS.Space.s16)
                    }
                }
                .padding(.top, DS.Space.s4).padding(.bottom, DS.Space.s28)
            }
            .scrollIndicators(.hidden)
            // Until the confirm sheet has fully gone, no other row opens one.
            .disabled(asking)
        }
        .background(DS.Color.bg.ignoresSafeArea())
        .overlay {
            if let state = store.navigation.versionRestore {
                RecoveryConfirmSheet(recovery: state.recovery).id(state.recovery.id)
            }
        }
        // While the confirm sheet is up (and above all while it restores) the page cannot be swiped away,
        // nor can a system sheet holding it be pulled down: the sheet's state, a failure included, stays.
        .dsEdgeSwipeBack(enabled: !asking)
        .interactiveDismissDisabled(asking)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .accessibilityIdentifier("recoveryVersions")
        .onAppear {
            store.navigation.versionPagesShown += 1
            // A sheet that was leaving when its view went away does not come back.
            if store.navigation.versionRestore?.closing == true { store.navigation.versionRestore = nil }
        }
        .onDisappear { store.navigation.versionPagesShown -= 1 }
        .task {
            if let fixture = store.redrawFixture {
                recoveries = fixture.recoveries
                if let target = fixture.confirmTarget {
                    store.navigation.versionRestore = VersionRestoreState(recovery: target, restoring: fixture == .versionsRestoring)
                }
                return
            }
            let repository = store.sync.repository
            do {
                let result = try await Task.detached(priority: .utility) { try repository.recoveries() }.value
                guard !Task.isCancelled else { return }
                recoveries = result
            } catch { if !Task.isCancelled { store.navigation.error = error.localizedDescription } }
        }
    }

    private func row(_ recovery: Recovery, now: Date, separator: Bool) -> some View {
        Button { store.navigation.versionRestore = VersionRestoreState(recovery: recovery) } label: {
            HStack(spacing: DS.Space.s12) {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: RedrawSpec.versionsAXGap) {
                        time(recovery)
                        operation(recovery)
                    }
                    .padding(.vertical, RedrawSpec.versionsAXVertical)
                } else {
                    time(recovery).frame(width: RedrawSpec.versionsTimeColumn, alignment: .leading)
                    operation(recovery)
                }
                Spacer(minLength: .zero)
                DS.Icon.chevron.view(size: typeSize.isAccessibilitySize ? RedrawSpec.versionsChevronAX : RedrawSpec.versionsChevron,
                                     color: DS.Color.chevron)
            }
            .padding(.horizontal, DS.Space.s16)
            .frame(minHeight: DS.Size.rowBill)
            .overlay(alignment: .bottom) {
                if separator {
                    DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RecoveryVersionsText.spoken(recovery, now: now))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("recoveryVersion_" + recovery.name)
    }

    private func time(_ recovery: Recovery) -> some View {
        Text(RecoveryVersionsText.time(recovery.date)).dsText(DS.Font.tLabelStrong)
            .foregroundStyle(DS.Color.ink)
    }

    private func operation(_ recovery: Recovery) -> some View {
        Text(RecoveryVersionsText.operation(recovery)).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
    }
}

/// The root's stand-in: a restore whose page went away (a lock takes the pages down) still shows its sheet,
/// its spinner, or its failure with 再试一次.
struct RecoveryConfirmRootHost: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if !store.ledger.locked, store.navigation.versionPagesShown == 0, let state = store.navigation.versionRestore, !state.closing {
            RecoveryConfirmSheet(recovery: state.recovery).id(state.recovery.id)
        }
    }
}

/// The confirm half sheet: one consequence line, then 恢复. While it restores nothing else takes a tap.
struct RecoveryConfirmSheet: View {
    let recovery: Recovery
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @State private var motion = EntrySheetMotion(settled: RedrawFixture.current != nil)

    private var state: VersionRestoreState? {
        guard let state = store.navigation.versionRestore, state.recovery.id == recovery.id else { return nil }
        return state
    }
    private var restoring: Bool { state?.restoring == true }
    /// Decided by the ledger, not by the page that led here: reached from 账本读不出来 directly or by way of
    /// 从备份恢复, the unreadable file is what is kept.
    private var entry: RecoveryVersionsEntry { store.ledger.loadFailure != nil ? .unreadable : .settings }

    var body: some View {
        let failure = state?.failure
        ZStack(alignment: .bottom) {
            // While restoring the scrim still takes the touch (so 返回 underneath cannot), but does not close.
            EntryScrimView(motion: motion, color: DS.Color.scrim, close: dismiss)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: .zero) {
                VStack(spacing: .zero) {
                    EntryGrabber()
                    Text(RecoveryVersionsText.confirmTitle(recovery, now: store.ledger.financialNow))
                        .dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, minHeight: RedrawSpec.confirmHeader, alignment: .leading)
                        .padding(.horizontal, DS.Space.s20)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                    .onChanged { if !restoring { motion.drag($0) } }
                    .onEnded { value in
                        guard !restoring else { return }
                        if motion.willDismiss(value) { store.navigation.versionRestore?.closing = true }
                        motion.release(value, reduced: reduced, onClose: close)
                    })
                consequence(failure)
                    .padding(.horizontal, DS.Space.s20).padding(.bottom, DS.Space.s20)
                // Off while the ledger cannot take a restore at all (loading, another storage task, a write
                // being recovered): no spin that comes straight back to 恢复.
                RecoveryRestoreButton(title: failure == nil ? "恢复" : "再试一次", restoring: restoring,
                                      enabled: store.restoreAvailable, action: restore)
                    .padding(.horizontal, DS.Space.s20)
            }
            // The content stops at the home indicator; the sheet's colour runs on under it.
            .background {
                UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous)
                    .fill(DS.Color.bg).ignoresSafeArea(edges: .bottom)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, dismiss)
            .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: close))
        }
        .accessibilityIdentifier("recoveryConfirm")
    }

    @ViewBuilder private func consequence(_ failure: String?) -> some View {
        if let failure {
            Text(failure).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.warnInk)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("recoveryFailure")
        } else {
            Text(entry.consequence).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Clears only this sheet's own version: a sheet still leaving never clears a newer pick.
    private func close() {
        if store.navigation.versionRestore?.recovery.id == recovery.id { store.navigation.versionRestore = nil }
    }

    private func dismiss() {
        guard !restoring else { return }
        store.navigation.versionRestore?.closing = true
        motion.close(reduced: reduced, onClose: close)
    }

    private func restore() {
        guard !restoring, store.redrawFixture == nil else { return }
        let id = recovery.id
        store.navigation.versionRestore?.restoring = true
        Task { @MainActor [store, reduced] in
            let outcome = await store.restoreVersion(recovery)
            guard store.navigation.versionRestore?.recovery.id == id else { return }
            switch outcome {
            case .restored:
                store.navigation.versionRestore = nil
            case .failed(let reason):
                store.navigation.versionRestore?.restoring = false
                withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduced, property: .opacity)) {
                    store.navigation.versionRestore?.failure = reason
                }
            case .notNow:
                store.navigation.versionRestore?.restoring = false
            }
        }
    }
}

private struct RecoveryRestoreButton: View {
    let title: String
    let restoring: Bool
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Space.s8) {
                if restoring { RecoverySpinner().accessibilityHidden(true) }
                Text(title).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.onAccent).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
            .dsPill(DS.Color.accent)
            .opacity(restoring || !enabled ? RedrawSpec.disabledOpacity : 1)
            .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
        .disabled(restoring || !enabled)
        .accessibilityIdentifier("recoveryRestore")
    }
}

/// The restoring ring on the primary button (canvas C1-Versions-Restoring): a quarter gap turning in place.
/// Under Reduce Motion it holds still.
private struct RecoverySpinner: View {
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        TimelineView(.animation(paused: reduced)) { tick in
            Circle().trim(from: 0, to: RedrawSpec.spinnerArc)
                .stroke(DS.Color.onAccent, style: StrokeStyle(lineWidth: RedrawSpec.spinnerStroke, lineCap: .round))
                .rotationEffect(.degrees(reduced ? 0 : tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: RedrawSpec.spinnerTurn) / RedrawSpec.spinnerTurn * 360))
                .frame(width: RedrawSpec.spinner, height: RedrawSpec.spinner)
        }
    }
}
