import SwiftUI
import YubaiDesignSystem
#if os(iOS)
import UIKit

/// The lock screen and the app-switcher cover live in their own window above the app's (YHU-31).
///
/// Locking no longer takes the pages down: the page stack, system sheets, the self-drawn sheets and their unsaved
/// drafts stay mounted underneath, and the lock only covers them. While it covers them, the app's window gives up
/// the keyboard and is hidden from VoiceOver, so neither the keyboard nor VoiceOver reaches past the lock.
///
/// Level: `.alert + 1`. System sheets, popovers, alerts and full-screen covers are presented inside the app's own
/// window, so any level above `.normal` covers them; `.alert + 1` also stays above any window UIKit or SwiftUI adds
/// for an alert. Face ID / Touch ID / passcode prompts are drawn by the system outside this process, so no app window
/// level can cover them. The keyboard's windows sit higher still, which is why locking puts the keyboard away rather
/// than trying to cover it.
@MainActor @Observable final class SecurityShield {
    /// The ledger is locked: `LockView`.
    private(set) var locked = false
    /// The app is not in front and the person asked for a lock: the brand cover hides the ledger in the app switcher.
    private(set) var covered = false
    /// The scene's phase, handed to the window's views: a separate hosting controller does not get the scene's own.
    private(set) var phase: ScenePhase = .active
    var wanted: Bool { locked || covered }

    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private weak var appWindow: UIWindow?
    /// The latest appearance, kept for a window made after it arrived: on a cold start the first update can come
    /// before the app's window is known.
    @ObservationIgnored private var colorScheme: ColorScheme?

    /// Called once the app's window is known: the shield window goes on the same scene.
    func attach(to appWindow: UIWindow, store: AppStore) {
        guard self.appWindow !== appWindow, let scene = appWindow.windowScene else { return }
        self.appWindow = appWindow
        window?.isHidden = true
        let window = UIWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: SecurityShieldRoot(shield: self).environment(store))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = true
        self.window = window
        applyColorScheme()
        apply(wasWanted: false, wasLocked: false)
    }

    func update(locked: Bool, covered: Bool, phase: ScenePhase, colorScheme: ColorScheme?) {
        let wasWanted = wanted, wasLocked = self.locked
        if self.locked != locked { self.locked = locked }
        if self.covered != covered { self.covered = covered }
        if self.phase != phase { self.phase = phase }
        self.colorScheme = colorScheme
        applyColorScheme()
        apply(wasWanted: wasWanted, wasLocked: wasLocked)
    }

    private func applyColorScheme() {
        window?.overrideUserInterfaceStyle = switch colorScheme {
        case .dark: .dark
        case .light: .light
        default: .unspecified
        }
    }

    /// The lock has finished fading out over the pages: the window goes away.
    func contentLeft() {
        if !wanted { window?.isHidden = true }
    }

    private func apply(wasWanted: Bool, wasLocked: Bool) {
        guard let window else { return }
        if wanted {
            window.isUserInteractionEnabled = true
            window.isHidden = false
            isolateAppWindows(true)
            // A lock (or leaving the app) puts the keyboard away: its windows sit above every app window. A cover for a
            // moment (Control Center, an incoming call) leaves typing as it was.
            if locked || phase == .background {
                UIView.performWithoutAnimation { appWindows.forEach { $0.endEditing(true) } }
            }
            if locked, !window.isKeyWindow { window.makeKey() }
        } else if wasWanted || !window.isHidden {
            // The pages take touches and VoiceOver back at once; the lock fades out over them, then the window hides.
            window.isUserInteractionEnabled = false
            isolateAppWindows(false)
            if window.isKeyWindow { appWindow?.makeKey() }
            // Only the lock fades out; a cover that was never a lock has nothing to wait for, so a cover that flickers
            // within one frame leaves no clear window behind.
            if !wasLocked { window.isHidden = true }
        }
    }

    /// Every window under the shield: the app's own and any UIKit or SwiftUI adds for an alert. The keyboard's sit
    /// above the shield and are left alone (locking puts the keyboard away instead).
    private var appWindows: [UIWindow] {
        guard let window, let scene = window.windowScene else { return [] }
        return scene.windows.filter { $0 !== window && $0.windowLevel.rawValue < window.windowLevel.rawValue }
    }

    private func isolateAppWindows(_ hidden: Bool) {
        var changed = false
        for appWindow in appWindows where appWindow.accessibilityElementsHidden != hidden {
            appWindow.accessibilityElementsHidden = hidden
            changed = true
        }
        if changed { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }
}

/// What the shield window shows: the lock screen, its amber bar, and the app-switcher cover above both.
private struct SecurityShieldRoot: View {
    let shield: SecurityShield
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    /// Mirrors `shield.locked`, so unlocking fades the lock out over the pages and then hides the window.
    @State private var lockShown = false
    /// Bumped on every lock change: only the latest unlock's fade may hide the window, never one an
    /// unlock → lock → unlock in quick succession left running.
    @State private var fadeGeneration = 0

    var body: some View {
        // `shield.locked` too, so the lock is drawn in the same pass the window shows (no empty frame over the pages).
        let showsLock = shield.locked || lockShown
        ZStack {
            if showsLock { LockView().transition(AnyTransition.opacity.passingTouchesWhenLeaving) }
            if shield.covered { LedgerPrivacyCover() }
        }
        .overlay(alignment: .bottom) {
            // Why unlocking failed, near the bottom edge; nothing from the ledger.
            if showsLock, !shield.covered, let bar = store.navigation.warning {
                WarningBarView(bar: bar).padding(.bottom, DS.Space.s20)
            }
        }
        .appErrors(drawsBar: false, lockScreen: true)
        .yubaiFont(YubaiFont.body).foregroundStyle(YubaiColor.label)
        .tint(YubaiColor.brandInk)
        .environment(\.scenePhase, shield.phase)
        .preferredColorScheme(store.rootColorScheme)
        .modifier(RedrawFixtureTypeSize(size: store.redrawFixture?.typeSize))
        #if DEBUG && targetEnvironment(simulator)
        // The app's window is hidden from accessibility under the lock; the UI tests read the probe here instead.
        .background { if UITestSupport.script != nil, shield.locked { UITestDiagnostics() } }
        #endif
        .onChange(of: shield.locked, initial: true) { _, locked in
            fadeGeneration &+= 1
            if locked { lockShown = true; return }
            guard lockShown else { if !shield.wanted { shield.contentLeft() }; return }
            let generation = fadeGeneration
            withAnimation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity)) { lockShown = false } completion: {
                if generation == fadeGeneration { shield.contentLeft() }
            }
        }
        .onChange(of: shield.covered) { _, covered in
            if !covered, !lockShown { shield.contentLeft() }
        }
    }
}

/// Over the app in the app switcher while the person has asked for a lock: the brand mark on the page colour.
private struct LedgerPrivacyCover: View {
    var body: some View {
        ZStack {
            YubaiColor.canvas.ignoresSafeArea()
            BrandMark(size: YubaiSize.tapMin * 2 + YubaiSpace.space8).accessibilityLabel("账本已保护")
        }
    }
}

/// Hands the app's window to the shield once SwiftUI has put the root in it.
private struct AppWindowReader: UIViewRepresentable {
    let found: @MainActor (UIWindow) -> Void

    func makeUIView(context: Context) -> ReaderView { ReaderView(found: found) }
    func updateUIView(_ view: ReaderView, context: Context) { view.found = found }

    final class ReaderView: UIView {
        var found: @MainActor (UIWindow) -> Void
        init(found: @escaping @MainActor (UIWindow) -> Void) {
            self.found = found
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { found(window) }
        }
    }
}

/// Installs the shield on the app's root and keeps it in step with the lock, the lock preference and the scene phase.
struct SecurityShieldHost: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var shield = SecurityShield()

    func body(content: Content) -> some View {
        content
            .background { AppWindowReader { shield.attach(to: $0, store: store) }.accessibilityHidden(true) }
            .onChange(of: state, initial: true) { _, state in
                shield.update(locked: state.locked, covered: state.covered, phase: state.phase, colorScheme: state.colorScheme)
            }
    }

    private var state: ShieldState {
        ShieldState(locked: store.ledger.locked,
                    // The widget, notifications and this cover read `lockEnabled` on purpose (`AppStore.lockActive`).
                    covered: phase != .active && store.ledger.preferences.lockEnabled,
                    phase: phase, colorScheme: store.rootColorScheme)
    }

    private struct ShieldState: Equatable {
        let locked: Bool
        let covered: Bool
        let phase: ScenePhase
        let colorScheme: ColorScheme?
    }
}
#endif
