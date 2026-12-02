import SwiftUI
import LocalAuthentication
import YubaiDesignSystem

/// What the last unlock attempt left on the lock screen. Cleared by the next tap on 解锁 or 用手机密码.
enum LockFeedback: Equatable {
    /// `authenticationFailed`: both buttons stay.
    case notRecognized
    /// `biometryLockout`: only the phone passcode is left.
    case lockedOut
}

/// Which biometry the phone unlocks with, read when the lock screen shows.
enum LockBiometry: Equatable {
    case face, touch
    /// Not enrolled or not available: the passcode is the only way in.
    case none

    static var current: LockBiometry {
        let context = LAContext()
        var failure: NSError?
        let usable = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &failure)
        // A locked-out sensor still tells its type; only a missing one falls back to the passcode alone.
        guard usable || failure?.code == LAError.biometryLockout.rawValue else { return .none }
        switch context.biometryType {
        case .faceID: return .face
        case .touchID: return .touch
        default: return .none
        }
    }

    var name: String { self == .touch ? "触控 ID" : "面容 ID" }
    var icon: DS.Icon { self == .touch ? .unlockTouch : .unlockFace }
}

/// 锁屏 (canvas C1-Lock / -Fail / -Locked / -Dark): the brand mark up top, the buttons on the bottom edge,
/// an amber bar above them when the last try did not work.
struct LockView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        let feedback = store.navigation.lockFeedback
        let biometry = store.lockBiometry
        ZStack(alignment: .top) {
            DS.Color.bg.ignoresSafeArea()
            BrandMark(size: RedrawSpec.lockBrand, background: DS.Color.bg)
                .foregroundStyle(DS.Color.ink)
                .accessibilityLabel("余白，账本已锁定")
                .padding(.top, RedrawSpec.lockBrandTop)
            VStack(spacing: feedback == .lockedOut || biometry == .none ? DS.Space.s20 : DS.Space.s16) {
                Spacer(minLength: .zero)
                if let feedback {
                    LockAmberBar(text: biometry.name + (feedback == .lockedOut ? " 已锁定" : " 没认出来"))
                        .padding(.horizontal, DS.Space.s16)
                        // Rises from space-28 below with bouncy; under Reduce Motion it only fades.
                        .transition((reduced ? AnyTransition.opacity : AnyTransition.offset(y: DS.Space.s28).combined(with: .opacity))
                            .animation(DSMotion.animation(.popIn, reduceMotion: reduced, property: .opacity)))
                }
                buttons(feedback: feedback, biometry: biometry)
                    .padding(.horizontal, DS.Space.s20)
            }
            .padding(.bottom, RedrawSpec.lockBottom)
            .animation(DSMotion.animation(.popIn, reduceMotion: reduced), value: feedback)
        }
        // Measured from the screen edges, as the canvas draws it.
        .ignoresSafeArea()
        .accessibilityIdentifier("lockedPage")
        .onChange(of: feedback) { _, next in
            guard let next else { return }
            AccessibilityNotification.Announcement(biometry.name + (next == .lockedOut ? " 已锁定" : " 没认出来")).post()
        }
    }

    @ViewBuilder private func buttons(feedback: LockFeedback?, biometry: LockBiometry) -> some View {
        if feedback == .lockedOut {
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
