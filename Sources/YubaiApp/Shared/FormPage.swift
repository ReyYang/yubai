import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

/// YHU-18 推页面: a form that types text is a pushed page, never a drawer over a scrim.
/// Back on the left, one text action on the right that says the result (加上、放进心愿单、完成), disabled until
/// the form can be kept. With changes, back asks 放弃改动 / 继续编辑 and the edge swipe is off.
/// A page opened as a draft (`draft`, see `ActiveDraftGuard`) also says whether it has changes, and asks the same
/// confirm when a shortcut would replace it; 放弃改动 then lets the shortcut open.
struct FormPage<Content: View>: View {
    let title: String
    let action: String
    let enabled: Bool
    var dirty = false
    /// The page's registered draft, if it was opened as one.
    var draft: UUID? = nil
    /// The confirm is up as the page opens (a design board).
    var confirmsDiscard = false
    /// The edge swipe may take the page back: false while a panel of the page's own is up over it.
    var swipesBack = true
    /// The confirm is going up: input of the page's own (the slot's keypad) steps down so nothing stays over it.
    var asksDiscard: (() -> Void)? = nil
    var identifier: String
    var actionIdentifier: String
    let save: () -> Void
    @ViewBuilder var content: () -> Content

    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store: AppStore?
    @State private var confirmingDiscard = false
    /// The shortcut the confirm answers (nil: the person's own back). Its buttons act on this one only.
    @State private var askingFor: UUID?

    var body: some View {
        VStack(spacing: .zero) {
            FormNavigationBar(title: title, action: action, enabled: enabled, actionIdentifier: actionIdentifier,
                              back: { if dirty { endEditing(); confirmingDiscard = true } else { dismiss() } }, save: save)
            ScrollView {
                VStack(alignment: .leading, spacing: .zero, content: content)
                    .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s8).padding(.bottom, DS.Space.s28)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(DS.Color.bg.ignoresSafeArea())
        .overlay {
            if confirmingDiscard { DiscardConfirm(keep: keep, discard: discard) }
        }
        .dsEdgeSwipeBack(enabled: !dirty && swipesBack)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .modifier(DraftRegistration(draft: draft, dirty: dirty, confirming: $confirmingDiscard, askingFor: $askingFor))
        .onAppear { if confirmsDiscard { confirmingDiscard = true } }
        .onChange(of: confirmingDiscard) { _, asking in if asking { asksDiscard?() } }
        // A container, so the action and the fields keep their own identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private func keep() {
        confirmingDiscard = false
        if draft != nil { store?.navigation.keepDraft(answering: askingFor) }
        askingFor = nil
    }

    private func discard() {
        guard let draft, let navigation = store?.navigation else { confirmingDiscard = false; dismiss(); return }
        // A newer shortcut than the one this confirm answers keeps the draft, and the confirm now answers it.
        guard navigation.leaveDraft(draft, answering: askingFor) else { askingFor = navigation.captureAwaitingDiscard?.id; return }
        confirmingDiscard = false; askingFor = nil
    }

    private func endEditing() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }
}

/// The page's side of `ActiveDraftGuard`: tells the registry whether the draft has changes, raises the confirm
/// when a shortcut would replace it, and folds the confirm away under the lock (the shortcut asks again after
/// unlocking: `NavigationState.reissueCaptureAfterUnlock`).
private struct DraftRegistration: ViewModifier {
    let draft: UUID?
    let dirty: Bool
    @Binding var confirming: Bool
    @Binding var askingFor: UUID?
    @Environment(AppStore.self) private var store: AppStore?

    @ViewBuilder func body(content: Content) -> some View {
        if let draft, let store {
            content
                .onChange(of: dirty, initial: true) { _, dirty in store.navigation.markDraft(draft, dirty: dirty) }
                .onChange(of: store.navigation.captureAwaitingDiscard?.id) { _, _ in
                    guard let pending = store.navigation.captureAwaitingDiscard, pending.owner == draft else { return }
                    #if os(iOS)
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    #endif
                    askingFor = pending.id; confirming = true
                }
                .onChange(of: store.ledger.locked) { _, locked in if locked { confirming = false; askingFor = nil } }
        } else {
            content
        }
    }
}

/// Back · title · the one action. Same height and back glyph as every other self-drawn bar.
struct FormNavigationBar: View {
    let title: String
    let action: String
    let enabled: Bool
    var actionIdentifier: String
    let back: () -> Void
    let save: () -> Void

    var body: some View {
        ZStack {
            Text(title).dsText(DS.Font.tTitle).lineLimit(1)
                .frame(minHeight: DS.Size.tapMin)
                .padding(.horizontal, OverviewSpec.accountNavWing)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: back) {
                    DSIconView(icon: .back, size: HomeSpec.navIcon, color: DS.Color.ink)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                        .contentShape(Rectangle())
                }.dsPressStyle().accessibilityLabel("返回").accessibilityIdentifier("BackButton")
                Spacer(minLength: .zero)
                Button(action: save) {
                    Text(action).dsText(DS.Font.tLabelStrong).foregroundStyle(enabled ? DS.Color.accentInk : DS.Color.chevron)
                        .padding(.horizontal, DS.Space.s12)
                        .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }
                .dsPressStyle().disabled(!enabled)
                .accessibilityIdentifier(actionIdentifier)
            }.padding(.horizontal, DS.Space.s8)
        }
        .foregroundStyle(DS.Color.ink)
    }
}

/// 放弃改动 / 继续编辑: shown at the moment back would lose typed changes.
struct DiscardConfirm: View {
    let keep: () -> Void
    let discard: () -> Void
    @State private var shown = false
    @Environment(\.dsReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            DS.Color.scrim.ignoresSafeArea().onTapGesture(perform: keep)
            VStack(spacing: DS.Space.s8) {
                Button(action: discard) {
                    Text("放弃改动").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.warnStrong)
                        .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH).dsPill(DS.Color.warnSoft)
                }.dsPressStyle().accessibilityIdentifier("discardChanges")
                DSButton("继续编辑", kind: .secondary, action: keep).accessibilityIdentifier("keepEditing")
            }
            .padding(DS.Space.s20)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .dsShadow(DS.Shadow.float)
            .padding(.horizontal, DS.Space.s28)
            .scaleEffect(shown || reduceMotion ? 1 : DSInteraction.floatScale)
            .opacity(shown ? 1 : .zero)
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, keep)
        }
        .onAppear { withAnimation(DSMotion.animation(.popIn, reduceMotion: reduceMotion, property: .opacity)) { shown = true } }
    }
}

/// A field box on a form page: raised, accent border while it has the keyboard or the keypad.
struct FormFieldBox<Content: View>: View {
    var active: Bool
    var minHeight = SettingsSpec.nameField
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, SettingsSpec.cardInset)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                    .strokeBorder(active ? DS.Color.accent : DS.Color.separator, lineWidth: active ? DS.Stroke.focus : DS.Stroke.hairline)
            }
    }
}

extension View {
    /// An older editor (manualSheetHeader) pushed as a page (YHU-18): its header shows 返回 and both 返回 and
    /// the action pop this page, even when the stack it is pushed on lives inside a drawer.
    func pushedForm() -> some View {
        environment(\.yubaiSheetSurface, false).environment(\.dsDrawerDismiss, nil)
    }
}
