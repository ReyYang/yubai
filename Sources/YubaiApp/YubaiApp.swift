import SwiftUI
import Observation
import LocalAuthentication
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
import BackgroundTasks
#elseif os(macOS)
import AppKit
#endif

enum Destination: String, CaseIterable, Identifiable {
    case ledger, insights, yubai
    var id: Self { self }
    var title: String { switch self { case .ledger: "账本"; case .insights: "全景"; case .yubai: "余白" } }
}
/// Kept for incoming presets from older feature pages; insights is now a tab.
enum LedgerMode: String, CaseIterable, Identifiable {
    case detail, whereTo = "where"
    var id: Self { self }
}
/// 其他页面跳到账本页时带的筛选；账本页读到后清空 `AppStore.ledgerPreset`。
struct LedgerPreset: Equatable {
    var mode: LedgerMode = .whereTo
    var interval: DateInterval? = nil
    var category: String? = nil
    var categories: Set<String>? = nil
    var search = ""
    var entryIDs: Set<UUID>? = nil
    var token = UUID()

    /// The bills this preset lets through on 首页.
    var billFilter: HomeBillFilter { HomeBillFilter(interval: interval, category: category, categories: categories, entryIDs: entryIDs) }
}
enum TabRoute: Hashable {
    case profile, wishlist
    case quickCapture, quickCards, quickMerchants, settingsAccounts, importHistory, backup, storage, frequent
    case formula, settings, savingRule, reserve
    case weekly(UUID?), whereCategory(title: String, categories: [String], isOther: Bool, selection: OverviewPeriodSelection), memories
    /// The 多花 card's page: the same everyday bills, amount and baseline as the card.
    case anomaly(category: String, selection: OverviewPeriodSelection)
    case triage([UUID])
    case entryDetail(UUID)
    case assets, accountDetail(UUID), recoveries
    case filteredBills(categories: Set<String> = [], interval: DateInterval? = nil, entryIDs: Set<UUID>)
    case cycleBills
    case recurring, categorySettings, aiSettings, accountEdit(UUID), wishesHub
}

struct TabNavigationLink<Content: View, Label: View>: View {
    @Environment(AppStore.self) private var store
    @Environment(\.yubaiSheetSurface) private var inSheet
    @Environment(\.surfaceNavigation) private var navigation
    let route: TabRoute
    let destination: () -> Content
    let label: () -> Label
    init(_ route: TabRoute, @ViewBuilder destination: @escaping () -> Content, @ViewBuilder label: @escaping () -> Label) {
        self.route = route; self.destination = destination; self.label = label
    }
    var body: some View {
        // A NavigationLink inside a List row makes the entire row navigable,
        // including sibling links and card buttons. A Button owns only its tap.
        Button {
            if inSheet { navigation.push(content: destination) }
            else { store.navigation.tabRouteRequest = route }
        } label: { label() }
            .hidesListDisclosure()
    }
}

enum AppSheet: Identifiable {
    case imports, accounts, backup, history, syncVersions, addEntry, addPlan
    case editEntry(UUID), editPlan(UUID), prefilledEntry(QuickEntryPrefill), screenshotCapture(Data?), screenshotReview(Data)
    case ask(String)
    case frequentEntries
    var id: String { String(describing: self) }
    var motionSource: String? {
        switch self {
        case .addEntry: nil
        case .ask: "ask"
        default: nil
        }
    }
}

@main struct YubaiApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(HomeActionDelegate.self) private var homeActionDelegate
    #endif
    #if os(macOS)
    @NSApplicationDelegateAdaptor(LedgerTerminationDelegate.self) private var terminationDelegate
    #endif
    @State private var store = AppStore.shared
    init() {
        #if DEBUG && targetEnvironment(simulator)
        UITestSupport.installDesignSystemHooks()
        #endif
        // Builds before 余白 dropped currencies queued a daily rate refresh and kept its state here.
        #if os(iOS)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: "app.yubai.personal.rates")
        #endif
        UserDefaults.standard.removeObject(forKey: "yubai.rateSync")
    }
    private var colorScheme: ColorScheme? {
        switch store.ledger.preferences.appearance {
        case "dark": .dark
        case "light": .light
        default: nil
        }
    }
    var body: some Scene {
        WindowGroup { launchRoot }
        #if os(macOS)
        .defaultSize(width: YubaiSize.desktopIdealWidth, height: YubaiSize.desktopIdealHeight)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("记一笔") { store.present(.addEntry, from: "add") }.keyboardShortcut("n").disabled(store.ledger.locked)
                Button("问余白") { store.openAsk() }.keyboardShortcut("k").disabled(store.ledger.locked)
            }
            CommandGroup(replacing: .undoRedo) { Button("撤销上一项修改") { store.undo() }.keyboardShortcut("z").disabled((store.ledger.undoLabel == nil && store.navigation.billUndo?.isLive != true) || store.ledger.locked) }
        }
        #endif
    }
    @ViewBuilder private var launchRoot: some View {
        #if DEBUG
        if let fixture = EntryFixture.launchMode {
            EntryFixtureScreen(mode: fixture, theme: EntryFixture.launchTheme)
        } else {
            normalLaunchRoot
        }
        #else
        normalLaunchRoot
        #endif
    }
    @ViewBuilder private var normalLaunchRoot: some View {
        #if DEBUG
        if UITestDesignSystemGallery.enabled {
            DesignSystemGalleryView(isolatedComponent: UITestDesignSystemGallery.component
                .flatMap(DesignSystemGalleryView.IsolatedComponent.init(rawValue:)))
                .preferredColorScheme(EntryFixture.launchTheme)
                #if targetEnvironment(simulator)
                .environment(\.dsReduceMotionOverride, UITestSupport.script != nil ? UITestSupport.reduceMotion : nil)
                #endif
        } else {
            applicationRoot
        }
        #else
        applicationRoot
        #endif
    }
    private var rootColorScheme: ColorScheme? {
        #if DEBUG
        if store.isDesignFixture { return EntryFixture.launchTheme ?? colorScheme }
        #endif
        return colorScheme
    }
    private var applicationRoot: some View {
        // A ledger boundary discards all tab NavigationPaths and pager state together.
        RootView().id(store.navigation.navigationRevision).environment(store).tint(YubaiColor.brandInk)
            .preferredColorScheme(rootColorScheme)
            #if os(macOS)
            .frame(minWidth: YubaiSize.desktopMinimumWidth, minHeight: YubaiSize.contentNarrow)
            #endif
    }
}

/// A failure raised on the lock screen is about unlocking: once unlocked it no longer applies.
private struct UnlockClearsWarning: ViewModifier {
    @Environment(AppStore.self) private var store
    func body(content: Content) -> some View {
        content.onChange(of: store.ledger.locked) { _, locked in if !locked { store.navigation.warning = nil } }
    }
}

/// Hides the pages from VoiceOver while an overlay is up. Its own view, so opening the
/// long-press menu or a sheet re-renders this modifier, not `RootView.body`.
/// Touch is left to each overlay's own scrim, which lets go as soon as the overlay starts closing:
/// blocking the pages here too held them until the close animation had ended (产品审计 4).
private struct RootCoveredByOverlay: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content
            .accessibilityHidden((store.entry.entrySheet != nil || store.navigation.billCardID != nil || store.navigation.billMenu != nil || store.showsOverviewOverlay || store.ask.request != nil) && !store.ledger.locked)
    }
}

/// Loading the ledger: the page background from the first frame. No spinner, no text.
private struct LedgerLoadingPlaceholder: View {
    var body: some View {
        DS.Color.bg.ignoresSafeArea().accessibilityHidden(true)
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Namespace private var motionNamespace
    @State private var tabPaths: [Destination: [TabRoute]] = [:]
    @State private var toastHeight = CGFloat.zero
    /// When the locked app went to the background (monotonic, as `RetainedDraft`); an unsaved 记一笔 left
    /// longer than `EntrySpec.draftLifetime` is dropped on return.
    @State private var backgroundedAt: ContinuousClock.Instant?
    private var hasToast: Bool { !store.ledger.locked && !store.showsOverviewOverlay && (store.navigation.unsortedUndo != nil || store.navigation.billUndo != nil || store.navigation.toast != nil) }
    #if os(iOS)
    @State private var keyboardVisible = false
    @State private var tabBarHeight = HomeSpec.tabHeight
    private var tabBarHidden: Bool { tabPaths[store.navigation.destination]?.isEmpty == false }
    /// The amber bar: above the undo bar on the pages, near the bottom edge on the lock screen.
    private var warningBottomPadding: CGFloat {
        if store.ledger.locked { return DS.Space.s20 }
        return toastBottomPadding + (hasToast ? toastHeight : .zero)
    }
    private var toastBottomPadding: CGFloat {
        if store.ask.request != nil { return keyboardVisible ? YubaiSpace.none : AskSpec.composerHeight }
        if keyboardVisible || tabBarHidden { return YubaiSpace.none }
        return tabBarHeight
    }
    #endif
    var body: some View {
        @Bindable var navigation = store.navigation
        // Keep the one AppSheet presenter on a concrete, stable host outside
        // the tab stacks, including while their root pages are off screen.
        ZStack {
            ZStack {
                if store.ledger.loadingLedger { LedgerLoadingPlaceholder() }
                else if store.ledger.locked { lockedView }
                else if let failure = store.ledger.loadFailure { recoveryView(failure) }
                else if store.ledger.needsOnboarding { OnboardView().transition(AnyTransition.opacity.passingTouchesWhenLeaving) }
                else { mainContentWithInboxLifecycle }
            }
            .modifier(RootCoveredByOverlay())
        }
        .environment(\.yubaiToastClearance, hasToast ? toastHeight : 0)
        .surfacePresentations()
        #if DEBUG && targetEnvironment(simulator) && os(iOS)
        .background { if UITestSupport.script != nil { UITestDiagnostics() } }
        #endif
        .sheet(item: $navigation.sheet, onDismiss: { if store.entry.entrySheet == nil { store.finishEntrySaveMotion(); store.entry.homeEntrySession = false } }) { sheet in
            NavigationStack { sheetView(sheet).surfaceNavigation() }.environment(store).tint(YubaiColor.brandInk)
                .environment(\.yubaiSheetSurface, true).environment(\.yubaiZoomNamespace, motionNamespace)
                .yubaiZoomDestination(store.navigation.sheetSource ?? sheet.motionSource)
                .appErrors().presentationDragIndicator(.visible).yubaiSheetBackground()
                .overlay {
                    // A settings sheet asked for from inside a system sheet shows above it.
                    if let sheet = store.navigation.settingsSheet { SettingsSheetHost(sheet: sheet).id(sheet).environment(store) }
                }
                .overlay { LedgerPrivacyCover() }
                #if os(macOS)
                .frame(minWidth: YubaiSize.sheetMinimumWidth, idealWidth: YubaiSize.sheetIdealWidth, minHeight: YubaiSize.sheetMinimumHeight, idealHeight: YubaiSize.sheetIdealHeight)
                #endif
        }
        .yubaiFont(YubaiFont.body).buttonStyle(TextLinkStyle()).toggleStyle(RowToggleStyle()).foregroundStyle(YubaiColor.label).background { PaperCanvas() }
        .environment(\.yubaiZoomNamespace, motionNamespace)
        .appErrors(drawsBar: false)
        .modifier(AskOverlayHost())
        .overlay(alignment: .bottom) {
            if !store.ledger.locked, !store.showsOverviewOverlay, store.entry.entrySheet == nil, let notice = store.navigation.unsortedUndo {
                Toast(text: HomeButler.privacyText(notice.label, hidden: store.ledger.preferences.hideAmounts), onUndo: { store.undoUnsorted(notice.id) }, onDismiss: {
                    if store.navigation.unsortedUndo?.id == notice.id { store.navigation.unsortedUndo = nil }
                }, messageIdentifier: "unsortedUndoMessage", undoIdentifier: "quickSortUndo")
                    .id(notice.id)
                    .deferredGeometryChange(for: CGFloat.self, of: { $0.size.height }) { toastHeight = $0 }
                    #if os(iOS)
                    .padding(.bottom, toastBottomPadding)
                    #else
                    .padding(.bottom, YubaiSize.buttonHeight + YubaiSpace.gapSection)
                    #endif
            } else if !store.ledger.locked, !store.showsOverviewOverlay, store.entry.entrySheet == nil, let notice = store.navigation.billUndo {
                Toast(text: notice.label, onUndo: { store.undoBillDeletion(notice.id) }, onDismiss: {
                    if store.navigation.billUndo?.id == notice.id { store.navigation.billUndo = nil }
                }, undoIdentifier: "billUndo", deadline: notice.deadline)
                    .id(notice.id)
                    .deferredGeometryChange(for: CGFloat.self, of: { $0.size.height }) { toastHeight = $0 }
                    #if os(iOS)
                    .padding(.bottom, toastBottomPadding)
                    #else
                    .padding(.bottom, YubaiSize.buttonHeight + YubaiSpace.gapSection)
                    #endif
                    .transition(.asymmetric(insertion: .identity, removal: AnyTransition.opacity.passingTouchesWhenLeaving.animation(DSMotion.animation(.dismiss, reduceMotion: reduceMotion, property: .opacity))))
            } else if !store.ledger.locked, !store.showsOverviewOverlay, store.entry.entrySheet == nil, let toast = store.navigation.toast {
                Toast(text: HomeButler.privacyText(toast, hidden: store.ledger.preferences.hideAmounts), onUndo: store.ledger.undoLabel == nil ? nil : { store.undo() }, onDismiss: { if store.navigation.toast == toast { store.navigation.toast = nil } }, deadline: store.navigation.toastDeadline)
                    .id(store.navigation.toastRevision)
                    .deferredGeometryChange(for: CGFloat.self, of: { $0.size.height }) { toastHeight = $0 }
                    #if os(iOS)
                    .padding(.bottom, toastBottomPadding)
                    #else
                    .padding(.bottom, YubaiSize.buttonHeight + YubaiSpace.gapSection)
                    #endif
                    .transition(.asymmetric(insertion: .identity, removal: AnyTransition.opacity.passingTouchesWhenLeaving.animation(DSMotion.animation(.dismiss, reduceMotion: reduceMotion, property: .opacity))))
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            if UITestSupport.script?.hasPrefix("v47-toast-") == true || (UITestSupport.script == "gallery" && ProcessInfo.processInfo.environment["YUBAI_GALLERY_TOAST"] == "1") {
                guard ProcessInfo.processInfo.environment["YUBAI_UI_TEST_TOAST_ON_RETURN"] != "1" else { return }
                // A synthetic, nonfinancial undo exercises the real global toast.
                showScriptedToast()
            }
        }
        #endif
        .onChange(of: store.entry.pendingEntrySave) { _, pending in if pending && store.navigation.sheet == nil && store.entry.entrySheet == nil { store.finishEntrySaveMotion() } }
        .onChange(of: hasToast) { _, showing in if !showing { toastHeight = 0 } }
        .onChange(of: store.navigation.sheet?.id) { _, id in if id == nil { store.navigation.sheetSource = nil } }
        #if os(iOS)
        .sensoryFeedback(.success, trigger: store.entry.entrySaveTrigger)
        .sensoryFeedback(.impact(weight: .medium), trigger: store.entry.entryDeleteTrigger)
        .sensoryFeedback(.impact(weight: .light), trigger: store.entry.undoTrigger)
        .sensoryFeedback(.impact(weight: .light), trigger: store.entry.fixedFlowSettleTrigger)
        #endif
        .onChange(of: phase) { _, newValue in
            if newValue == .background { store.dismissToastsOnBackground() }
            guard !store.ledger.loadingLedger, !store.isDesignFixture else { return }
            if newValue == .background { store.flushBeforeSuspension() }
            if newValue == .active {
                store.purgeExpiredEntries(); store.ask.expireIfNeeded(ledgerID: store.ledger.current.id); store.ledger.refreshTimeDerived(); IntelligenceRuntime.cloud.refresh()
                Task { await store.configureSync(); store.runCycleMaintenance() }
            }
            if newValue == .background && store.ledger.preferences.lockEnabled {
                // The lock only covers the screen: an open 记一笔 and its draft wait underneath. A sheet that
                // already saved or was already leaving was only animating away, so it goes now: after unlock it
                // would come back unsavable, or reopen what the person had just closed. A cancelled draft is retained.
                if let sheet = store.entry.entrySheet, sheet.didSave || sheet.leaving { store.entry.entrySheet = nil }
                store.cancelEntrySaveMotion(); store.navigation.sheet = nil; store.navigation.billCardID = nil; store.navigation.billMenu = nil; store.overview.reviewPeriodSheet = nil; store.overview.accountValuationTarget = nil; store.navigation.settingsSheet = nil; store.ask.request = nil; store.ask.cancel(); store.navigation.toast = nil; store.navigation.warning = nil; store.ledger.locked = true
                backgroundedAt = .now
            }
            if newValue == .active, let left = backgroundedAt {
                backgroundedAt = nil
                if left.duration(to: .now) >= EntrySpec.draftLifetime {
                    store.entry.entrySheet = nil; store.entry.retainedEntryDraft = nil
                }
            }
        }
        .task(id: phase == .active && !store.ledger.locked) {
            await store.waitForLedger()
            guard !Task.isCancelled, phase == .active, !store.ledger.locked, !store.isDesignFixture else { return }
            await store.refreshAtPostingDates()
        }
        .task {
            await store.waitForLedger()
            guard !Task.isCancelled, !store.isDesignFixture else { return }
            if let url = store.navigation.pendingOpenURL { store.navigation.pendingOpenURL = nil; openURL(url) }
            store.purgeExpiredEntries()
            if !store.ledger.locked, store.navigation.pendingSavingPage { store.navigation.pendingSavingPage = false; store.openSavingPage() }
            if !store.ledger.locked, let pending = store.navigation.pendingQuickSheet { store.navigation.pendingQuickSheet = nil; store.requestCaptureSheet(pending) }
            await store.configureSync(); store.runCycleMaintenance()
        }
        .modifier(RootBackgroundTasks())
        .overlay(alignment: .top) {
            if !store.ledger.locked, store.entry.entrySheet == nil, store.sync.syncBusy || store.sync.syncChoice != nil {
                VStack(spacing: YubaiSpace.gapGroup) {
                    if store.sync.syncBusy { ProgressView(store.sync.syncStatus ?? "正在从 iCloud 读取…") }
                    if store.sync.syncChoice != nil { Button("选择同步账本版本") { store.navigation.sheet = .syncVersions }.accessibilityIdentifier("openSyncVersionChoice") }
                }.padding(YubaiSpace.insetCard).background(YubaiColor.raised)
            }
        }
        .modifier(BillActionOverlays())
        .overlay {
            if !store.ledger.locked, let id = store.navigation.billCardID,
               let entry = store.ledger.current.entries.first(where: { $0.id == id }) {
                let opening = store.navigation.billCardOpening
                BillFloatingCardOverlay(entry: entry, onClose: { if store.navigation.billCardOpening == opening { store.navigation.billCardID = nil } }).id(opening)
            }
        }
        .overlay {
            if !store.ledger.locked, let model = store.entry.entrySheet {
                EntrySheetOverlay(model: model, onClose: { store.closeEntrySheet(model.id) }, onReceipt: {
                    guard let screenshot = model.draft.screenshot else { return }
                    model.retainDraft()
                    store.closeEntrySheet(model.id)
                    store.requestCaptureSheet(.screenshotReview(screenshot))
                })
                .id(model.id)
            }
        }
        .overlay {
            if !store.ledger.locked {
                if let selection = store.overview.reviewPeriodSheet {
                    let opening = store.overview.reviewPeriodOpening
                    ReviewPeriodSheetOverlay(ledger: store.ledger.current, now: store.ledger.financialNow,
                                             selection: selection, rememberedRange: store.overview.customRange,
                                             settled: store.overviewFixture == .period, apply: store.overview.applyPeriod,
                                             close: { if store.overview.reviewPeriodOpening == opening { store.overview.reviewPeriodSheet = nil } })
                        .id(opening)
                } else if let target = store.overview.accountValuationTarget,
                          let account = store.accountBeingValued {
                    AccountValuationSheetOverlay(target: target, account: account, book: store.ledger.balance(account),
                                                  initial: store.overview.accountValuationInitial, close: { store.overview.accountValuationTarget = nil })
                        .id(target)
                } else if store.navigation.sheet == nil, let sheet = store.navigation.settingsSheet {
                    SettingsSheetHost(sheet: sheet).id(sheet)
                }
            }
        }
        .modifier(UnlockClearsWarning())
        .onChange(of: store.accountBeingValued?.id) { _, id in
            if id == nil { store.overview.accountValuationTarget = nil }
        }
        .overlay(alignment: .bottom) {
            // The amber bar sits where the undo bar sits, above it when both show, and above the custom sheets.
            // On the lock screen it says why unlocking failed (the reason only, no ledger content).
            if store.navigation.errorHosts.count <= 1, let bar = store.navigation.warning {
                WarningBarView(bar: bar)
                    #if os(iOS)
                    .padding(.bottom, warningBottomPadding)
                    #else
                    .padding(.bottom, YubaiSize.buttonHeight + YubaiSpace.gapSection)
                    #endif
            }
        }
        .overlay { LedgerPrivacyCover() }
        .onOpenURL { url in
            if store.ledger.loadingLedger { store.navigation.pendingOpenURL = url }
            else { openURL(url) }
        }
        .onChange(of: store.ledger.locked) { _, value in if !value { Task { await store.configureSync(); store.runCycleMaintenance() }; if store.navigation.pendingSavingPage { store.navigation.pendingSavingPage = false; store.openSavingPage() }; if let pending = store.navigation.pendingQuickSheet { store.navigation.pendingQuickSheet = nil; store.requestCaptureSheet(pending) }
            else if let url = store.navigation.importedURL { store.navigation.sheet = url.pathExtension.lowercased() == "yubaibackup" ? .backup : .imports } } }
    }
    private var mainContentWithInboxLifecycle: some View {
        mainContent.onAppear {
            if !store.navigation.fixtureRoutes.isEmpty { tabPaths[.ledger] = store.navigation.fixtureRoutes; store.navigation.fixtureRoutes = [] }
        }
    }

    private func openURL(_ url: URL) {
        if url.scheme?.lowercased() == "yubai" { store.handleCaptureURL(url); return }
        guard url.isFileURL else { return }
        store.navigation.importedURL = url
        if !store.ledger.locked { store.navigation.sheet = url.pathExtension.lowercased() == "yubaibackup" ? .backup : .imports }
    }
    @ViewBuilder var mainContent: some View {
        @Bindable var navigation = store.navigation
        #if os(macOS)
        NavigationSplitView {
            List(Destination.allCases, selection: $navigation.destination) { d in
                Label { Text(d.title) } icon: {
                    DestinationGlyph(destination: d, selected: store.navigation.destination == d, size: YubaiFont.tabIcon.size)
                }.tag(d).accessibilityIdentifier("tab_" + d.rawValue)
            }.listStyle(.sidebar).navigationTitle("余白")
                .navigationSplitViewColumnWidth(min: YubaiSize.sidebarMinimumWidth, ideal: YubaiSize.sidebarIdealWidth, max: YubaiSize.sidebarMaximumWidth)
        } detail: {
            NavigationStack(path: Binding(get: { tabPaths[store.navigation.destination] ?? [] }, set: { tabPaths[store.navigation.destination] = $0 })) {
                tabRoot(store.navigation.destination).navigationDestination(for: TabRoute.self) { tabDestination($0) }
            }.id(store.navigation.destination)
        }
        .onChange(of: store.navigation.tabRouteRequest, initial: true) { _, route in
            if let route { openTabRoute(route) }
        }
        #else
        let generation = store.navigation.navigationRevision
        let activeTab: Destination = store.navigation.destination == .insights ? .insights : .ledger
        ZStack {
            tabNavigation(activeTab, generation: generation)
                .id("\(generation)-\(activeTab.rawValue)")
            QuickRepeatOverlay()
        }
            .overlay(alignment: .bottom) { tabBarOverlay }
            .onChange(of: store.navigation.navigationRevision) { _, _ in tabPaths = [:] }
            .onChange(of: store.navigation.tabRouteRequest, initial: true) { _, route in
                if let route { openTabRoute(route) }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in keyboardVisible = false }
        #endif
    }
    #if os(iOS)
    #if DEBUG && targetEnvironment(simulator)
    private func showScriptedToast() {
        if store.update("截图控件", entryMotion: false, showToast: false, { $0.preferences.profileColdStartDone.toggle() }) {
            store.navigation.toast = UITestSupport.script == "v47-toast-short" ? "已删除 · 午饭 28.00" : "已删除 · 为了搬家以后和家人朋友一起长期使用而认真挑选的生活用品 2 笔"
        }
    }
    #endif
    @ViewBuilder private var tabBarOverlay: some View {
        // Always mounted on root pages: sheets, overlays and the keyboard cover it instead of removing it.
        if !tabBarHidden && store.selection.active && store.navigation.destination == .ledger {
            // Canvas Q-Select: while picking bills the bar becomes 改分类 / 删除.
            HomeSelectionActionBar(onHeight: { tabBarHeight = max(HomeSpec.tabHeight, $0) })
                .ignoresSafeArea(.keyboard)
                .transition(.opacity.animation(DSMotion.animation(.layout, reduceMotion: reduceMotion, property: .opacity)))
        } else if !tabBarHidden {
            DSTabBar(selection: Binding(get: {
                store.navigation.destination == .insights ? .overview : .home
            }, set: { selected in
                let target: Destination = selected == .home ? .ledger : .insights
                store.selection.end()
                if target == store.navigation.destination { store.navigation.rootScrollRequest[target, default: 0] += 1 }
                else { store.navigation.destination = target }
            }), onEntry: addEntry, onEntryHold: { if !store.ledger.accounts.isEmpty { store.navigation.oftenMenu = true } })
            // The bar's background alone extends into the bottom safe area.
            .onGeometryChange(for: CGFloat.self) { max(HomeSpec.tabHeight, $0.size.height) } action: {
                tabBarHeight = $0
            }
            .ignoresSafeArea(.keyboard)
            .accessibilityElement(children: .contain).accessibilityIdentifier("mainNavigation")
            .uiTestAccessibilityValue("destination=\(store.navigation.destination.rawValue)")
            #if DEBUG && targetEnvironment(simulator)
            .onAppear {
                if ProcessInfo.processInfo.environment["YUBAI_UI_TEST_TOAST_ON_RETURN"] == "1",
                   tabPaths[store.navigation.destination]?.isEmpty == true { showScriptedToast() }
            }
            #endif
        }
    }

    private func addEntry() {
        store.entry.homeEntrySession = true
        if store.ledger.accounts.isEmpty { store.beginFirstEntry() }
        else { store.requestCaptureSheet(.addEntry) }
    }

    private func tabNavigation(_ d: Destination, generation: UInt64) -> some View {
        NavigationStack(path: Binding(get: { tabPaths[d] ?? [] }, set: {
            guard generation == store.navigation.navigationRevision, store.navigation.destination == d else { return }
            tabPaths[d] = $0
        })) {
            tabRoot(d).background(YubaiColor.canvas.ignoresSafeArea())
                .navigationDestination(for: TabRoute.self) { tabDestination($0) }
        }.toolbarBackground(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .accessibilityElement(children: .contain).accessibilityIdentifier("rootPage_" + d.rawValue)
            .environment(\.isScrollEnabled, true)
            .scrollClipDisabled(false)
            .background(YubaiColor.canvas.ignoresSafeArea())
    }
    #endif
    private func openTabRoute(_ route: TabRoute) {
        // Leaving 首页 for another page ends picking bills.
        store.selection.end()
        if case .entryDetail(let id) = route {
            if store.ledger.current.activeEntries.contains(where: { $0.id == id }) { store.navigation.billCardID = id }
            else { store.navigation.error = "找不到账单。" }
        }
        else if case let .filteredBills(categories, interval, entryIDs) = route {
            tabPaths[.ledger] = []
            store.navigation.ledgerPreset = LedgerPreset(mode: .detail, interval: interval, categories: categories.isEmpty ? nil : categories, entryIDs: entryIDs)
            store.navigation.destination = .ledger
        }
        else if route == .assets {
            store.overview.segment = .assets
            tabPaths[.insights] = []
            store.navigation.destination = .insights
        }
        else { tabPaths[store.navigation.destination, default: []].append(route) }
        store.navigation.tabRouteRequest = nil
    }

    @ViewBuilder private func tabDestination(_ route: TabRoute) -> some View {
        switch route {
        case .profile: ProfileView()
        case .wishlist: WishlistView()
        case .formula: BudgetDetailView(startsEditing: HomeFixture.current?.editsBudget == true)
        case .entryDetail(let id): BillDetailRoute(entryID: id)
        case .cycleBills: CycleBillsView()
        case .settings: SettingsView()
        case .recurring: RecurringView()
        case .categorySettings: CategorySettingsView()
        case .aiSettings: AISettingsView()
        case .wishesHub: WishesHubView()
        case .accountEdit(let id): AccountEditView(accountID: id)
        case .savingRule: SavingsView()
        case .reserve: ReserveView()
        case .weekly(let id): weeklyDestination(id)
        case .settingsAccounts: SettingsAccountsPage()
        case .assets, .filteredBills: EmptyView()
        case .accountDetail(let id): AccountDetailView(accountID: id)
        case .recoveries: RecoveriesView()
        case let .whereCategory(title, categories, isOther, selection): ReviewDrillView(title: title, categories: categories, isOther: isOther, selection: selection)
        case let .anomaly(category, selection): ReviewDrillView(title: category, categories: [category], isOther: false, selection: selection, anomaly: true)
        case .triage(let ids): LetterTriageView(entryIDs: ids)
        case .memories: MemoryView()
        case .frequent: FrequentEntriesView()
        case .quickCapture: QuickCaptureSettingsView()
        case .quickCards: QuickCardsView()
        case .quickMerchants: QuickMerchantsView()
        case .importHistory: ImportHistoryView()
        case .backup: BackupView()
        case .storage: StorageView()
        }
    }
    @ViewBuilder private func weeklyDestination(_ id: UUID?) -> some View {
        if let id { LetterDetailView(cardID: id) } else { WeeklyReviewView() }
    }
    private func tabRoot(_ d: Destination) -> some View {
        #if os(macOS)
        ZStack(alignment: .bottom) {
            destination(d).frame(maxWidth: .infinity, maxHeight: .infinity)
            if d == .ledger && store.navigation.sheet == nil && store.entry.entrySheet == nil && !store.showsOverviewOverlay {
                HomeEntryPill(title: store.ledger.homeHero.isFirstOpen ? "记第一笔" : "记一笔", action: {
                    store.entry.homeEntrySession = true
                    if store.ledger.accounts.isEmpty { store.beginFirstEntry() } else { store.requestCaptureSheet(.addEntry) }
                }, quick: { store.navigation.sheet = .frequentEntries })
                    .padding(.bottom, YubaiSpace.gapSection)
            }
        }.background(YubaiColor.canvas)
        #else
        destination(d).frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.yubaiRootNavigationHeight, tabBarHeight)
        #endif
    }
    @ViewBuilder func destination(_ d: Destination) -> some View {
        switch d {
        case .insights: OverviewTabView()
        case .ledger: LedgerTabView(navigationRevision: store.navigation.navigationRevision)
        case .yubai: SettingsView()
        }
    }
    @ViewBuilder func sheetView(_ sheet: AppSheet) -> some View {
        switch sheet {
        case .addEntry, .prefilledEntry, .editEntry: EmptyView()
        case .screenshotCapture(let data): ScreenshotCaptureView(imageData: data)
        case .screenshotReview(let data): ScreenshotCaptureView(imageData: data)
        case .addPlan: FixedFlowEditor()
        case .editPlan(let id): FixedFlowEditor(planID: id)
        case .imports: ImportView()
        case .accounts: AccountsView()
        case .ask: EmptyView()
        case .backup: BackupView()
        case .history: RecoveryVersionsView()
        case .syncVersions: SyncVersionsView()
        case .frequentEntries: FrequentEntriesView().manualSheetHeader("编辑常用", cancelTitle: "关闭", showsAction: false)
        }
    }
    var lockedView: some View {
        VStack(spacing: YubaiSpace.space8) {
            Spacer()
            BrandMark(size: YubaiSize.tapMin * 2 + YubaiSpace.space8).accessibilityLabel("余白，账本已锁定")
            Spacer()
            Button("解锁") { Task { await store.unlock() } }.buttonStyle(PrimaryButtonStyle())
            #if os(iOS)
            Button("用手机密码") { Task { await store.unlock(useBiometrics: false) } }
                .frame(minHeight: YubaiSize.tapMin).accessibilityHint("打开设备身份验证，可使用手机密码解锁")
            #else
            Button("用设备密码") { Task { await store.unlock(useBiometrics: false) } }.frame(minHeight: YubaiSize.tapMin)
            #endif
        }.padding(YubaiSpace.insetPage).accessibilityIdentifier("lockedPage")
    }
    func recoveryView(_ message: String) -> some View {
        VStack(spacing: YubaiSpace.gapSection) { DSIconView(icon: .warning, size: YubaiFont.amountDisplay.size); Text("账本需要恢复").yubaiFont(YubaiFont.lead); Text(message).foregroundStyle(YubaiColor.labelSecondary); Button("查看本地恢复记录") { store.navigation.sheet = .history }; Button("从备份恢复") { store.navigation.sheet = .backup } }.padding(YubaiSpace.gapSection).frame(maxWidth: YubaiSize.sheetMinimumWidth)
    }
}

private struct RootBackgroundTasks: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        if !store.isDesignFixture {
            content.modifier(ButlerRefreshTask()).modifier(WeeklyPushTask()).modifier(ButlerNoticeCleanupTask())
        } else {
            content
        }
    }
}

/// Ledger-dependent task identity stays outside the pager's observation scope.
private struct ButlerRefreshTask: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content.task(id: "\(store.ledger.current.id)-\(store.ledger.current.updatedAt)-\(store.ledger.locked)-\(store.organizer.organizingBatchID != nil)-\(phase)-\(IntelligenceRuntime.isConfigured)-\(IntelligenceRuntime.cloud.model)-\(IntelligenceRuntime.cloud.unavailableModel ?? "")") {
            await store.waitForLedger()
            if !Task.isCancelled, phase == .active { await store.refreshButler() }
        }
    }
}
private struct WeeklyPushTask: ViewModifier {
    @Environment(AppStore.self) private var store
    func body(content: Content) -> some View {
        content.task(id: WeeklyPushKey(enabled: store.ledger.preferences.weeklyLetterPush, time: store.ledger.preferences.reviewTime)) {
            await store.waitForLedger()
            guard !Task.isCancelled else { return }
            await WeeklyPush.sync(enabled: store.ledger.preferences.weeklyLetterPush, time: store.ledger.preferences.reviewTime)
        }
    }
}
/// 问余白 above the page and its bar, under the toast and the entry editor it can open.
private struct AskOverlayHost: ViewModifier {
    @Environment(AppStore.self) private var store
    func body(content: Content) -> some View {
        content.overlay {
            if !store.ledger.locked, let request = store.ask.request {
                AskSheetOverlay(request: request, close: { if store.ask.request?.id == request.id { store.ask.request = nil } }).id(request.id)
            }
        }
    }
}
private struct WeeklyPushKey: Equatable { let enabled: Bool; let time: WeeklyReviewTime }
private struct LedgerPrivacyCover: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    var body: some View {
        if (phase != .active || store.ledger.locked) && store.ledger.preferences.lockEnabled {
            if phase != .active { ZStack { YubaiColor.canvas.ignoresSafeArea(); BrandMark(size: YubaiSize.tapMin * 2 + YubaiSpace.space8).accessibilityLabel("账本已保护") } }
        }
    }
}

#if os(macOS)
/// AppKit keeps the process alive while the disk queue drains, without blocking
/// the UI thread on a serial queue that may be pruning or encoding a ledger.
@MainActor final class LedgerTerminationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task { @MainActor in
            await AppStore.shared.waitForLedger()
            await AppStore.shared.flushPersistence()
            await AppStore.shared.ledger.ledgerWriter.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
#endif
