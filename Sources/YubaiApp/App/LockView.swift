import SwiftUI
import LocalAuthentication
import YubaiDesignSystem

/// What the last unlock attempt left on the lock screen. Cleared by the next tap on 解锁 or 用手机密码.
enum LockFeedback: Equatable {
    /// `authenticationFailed`: both buttons stay.
    case notRecognized
}

/// The phone's biometry as the lock screen shows it. Kept as state on the store and read again when the lock
/// screen appears and after every unlock attempt, so the buttons follow the phone (a lockout outlasts a
/// cancelled passcode prompt; a sensor turned off falls back to the passcode alone).
struct LockBiometryState: Equatable {
    var kind: LockBiometry
    /// `biometryLockout`: only the phone passcode is left.
    var lockedOut = false

    static func read() -> LockBiometryState {
        let context = LAContext()
        var failure: NSError?
        let usable = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &failure)
        let lockedOut = failure?.code == LAError.biometryLockout.rawValue
        // A locked-out sensor still tells its type; only a missing one leaves the passcode alone.
        guard usable || lockedOut else { return LockBiometryState(kind: .none) }
        switch context.biometryType {
        case .faceID: return LockBiometryState(kind: .face, lockedOut: lockedOut)
        case .touchID: return LockBiometryState(kind: .touch, lockedOut: lockedOut)
        default: return LockBiometryState(kind: .none)
        }
    }
}

/// Which biometry the phone unlocks with.
enum LockBiometry: Equatable {
    case face, touch
    /// Not enrolled or not available: the passcode is the only way in.
    case none

    var name: String { self == .touch ? "触控 ID" : "面容 ID" }
    var icon: DS.Icon { self == .touch ? .unlockTouch : .unlockFace }
}

/// 锁屏 (canvas C1-Lock / -Fail / -Locked / -Dark): the brand mark up top, the buttons on the bottom edge,
/// an amber bar above them when the last try did not work.
struct LockView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let state = store.navigation.lockBiometry
        let biometry = state.kind
        let notice = Self.notice(state: state, feedback: store.navigation.lockFeedback)
        ZStack(alignment: .top) {
            DS.Color.bg.ignoresSafeArea()
            BrandMark(size: RedrawSpec.lockBrand, background: DS.Color.bg)
                .foregroundStyle(DS.Color.ink)
                .accessibilityLabel("余白，账本已锁定")
                .padding(.top, RedrawSpec.lockBrandTop)
            VStack(spacing: state.lockedOut || biometry == .none ? DS.Space.s20 : DS.Space.s16) {
                Spacer(minLength: .zero)
                if let notice {
                    LockAmberBar(text: notice)
                        .padding(.horizontal, DS.Space.s16)
                        // Rises from space-28 below with bouncy; under Reduce Motion it only fades.
                        .transition((reduced ? AnyTransition.opacity : AnyTransition.offset(y: DS.Space.s28).combined(with: .opacity))
                            .animation(DSMotion.animation(.popIn, reduceMotion: reduced, property: .opacity)))
                }
                buttons(state: state)
                    .padding(.horizontal, DS.Space.s20)
            }
            .padding(.bottom, RedrawSpec.lockBottom)
            .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: notice)
        }
        // Measured from the screen edges, as the canvas draws it.
        .ignoresSafeArea()
        // A container, so 解锁 and 用手机密码 keep their own identifiers instead of taking the page's.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lockedPage")
        .onAppear { store.refreshLockBiometry() }
        // Back from Settings (a lockout cleared, Face ID turned on): the buttons follow the phone again.
        .onChange(of: phase) { _, now in if now == .active { store.refreshLockBiometry() } }
        .onChange(of: notice) { _, next in
            guard let next else { return }
            AccessibilityNotification.Announcement(next).post()
        }
    }

    /// 「面容 ID 已锁定」 while the sensor is locked out, else 「面容 ID 没认出来」 after a failed try.
    static func notice(state: LockBiometryState, feedback: LockFeedback?) -> String? {
        if state.lockedOut { return state.kind.name + " 已锁定" }
        if feedback == .notRecognized { return state.kind.name + " 没认出来" }
        return nil
    }

    @ViewBuilder private func buttons(state: LockBiometryState) -> some View {
        let biometry = state.kind
        if state.lockedOut {
            LockPrimaryButton(title: "用手机密码", icon: nil) { unlock(biometrics: false) }
                .accessibilityIdentifier("unlockPasscode")
        } else if biometry == .none {
            LockPrimaryButton(title: "解锁", icon: nil) { unlock(biometrics: false) }
                .accessibilityIdentifier("unlock")
        } else {
            VStack(spacing: DS.Space.s8) {
                LockPrimaryButton(title: "解锁", icon: biometry.icon) { unlock(biometrics: true) }
                    .accessibilityIdentifier("unlock")
                Button { unlock(biometrics: false) } label: {
                    Text("用手机密码").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.accentInk)
                        .padding(.horizontal, DS.Space.s12)
                        .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }
                .dsPressStyle()
                .accessibilityIdentifier("unlockPasscode")
            }
        }
    }

    private func unlock(biometrics: Bool) {
        Task { await store.unlock(useBiometrics: biometrics) }
    }
}

private struct LockPrimaryButton: View {
    let title: String
    let icon: DS.Icon?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Space.s8) {
                if let icon { icon.view(size: DS.Size.icon, color: DS.Color.onAccent).accessibilityHidden(true) }
                Text(title).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.onAccent).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
            .dsPill(DS.Color.accent)
            .contentShape(Capsule(style: .continuous))
        }
        .dsPressStyle()
    }
}

/// The lock screen's amber bar: stays until the next tap on 解锁 or 用手机密码.
private struct LockAmberBar: View {
    let text: String

    var body: some View {
        HStack(spacing: DS.Space.s8) {
            DS.Icon.warning.view(size: RedrawSpec.amberIcon, color: DS.Color.warnStrong).accessibilityHidden(true)
            Text(text).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.warnStrong)
            Spacer(minLength: .zero)
        }
        .padding(.horizontal, DS.Space.s16)
        .frame(minHeight: RedrawSpec.amberBarMin)
        .background(DS.Color.warnSoft, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lockFeedback")
    }
}
