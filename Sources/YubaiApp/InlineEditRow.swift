import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

/// What a row's commit made of the typed text.
enum InlineEditOutcome: Equatable {
    case saved
    /// Stay focused, mark the row warn and say why (同名账户…).
    case problem(String)
    /// The store refused and already said why (AppErrorPresenter): end without a tap.
    case failed
}

/// YHU-18 行内编辑行: a short value changed where it is shown. No sheet, no scrim.
/// Tap focuses the row in place; Return or leaving the field commits; an empty or unchanged
/// value restores. A problem keeps the row focused with a warn border and one reason line;
/// leaving it then restores the old value. Escape (VoiceOver or a hardware key) gives up.
struct InlineEditRow: View {
    let label: String
    let value: String
    var placeholder: String? = nil
    var identifier: String
    var hint = "改名"
    var submitLabel: SubmitLabel = .done
    var selectsAll = true
    var separator = false
    /// Tells the page the system keyboard is about to own the slot (a keypad there steps aside).
    var editingChanged: ((Bool) -> Void)? = nil
    let commit: (String) -> InlineEditOutcome

    @State private var editing = false
    @FocusState private var focused: Bool

    var body: some View {
        if editing {
            InlineEditField(label: label, initial: value, placeholder: placeholder ?? label, identifier: identifier,
                            submitLabel: submitLabel, selectsAll: selectsAll, keepsFocusAfterSave: false,
                            focused: $focused, commit: commit) { editing = false; editingChanged?(false) }
                .onAppear { editingChanged?(true) }
        } else {
            Button { editing = true } label: {
                InlineEditLayout(separator: separator) {
                    Text(label).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink)
                } value: {
                    Text(value.isEmpty ? (placeholder ?? "") : value).dsText(DS.Font.tBody)
                        .foregroundStyle(DS.Color.ink3).lineLimit(1).truncationMode(.middle)
                }
            }
            .dsPressStyle()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityHint(hint)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(identifier)
        }
    }
}

/// 「+ 添加小类」: the same row becomes an empty field; Return adds and leaves a fresh empty field below.
struct InlineAddRow: View {
    let title: String
    var placeholder: String? = nil
    var identifier: String
    var separator = true
    var metrics = InlineRowMetrics.subcategory
    var iconSize = SettingsSpec.addIcon
    var iconGap = HomeSpec.gap6
    /// Return adds and opens the next empty field (添加小类); false ends after one (添加卡 goes on to pick an account).
    var continues = true
    let commit: (String) -> InlineEditOutcome

    @State private var editing = false
    @FocusState private var focused: Bool

    var body: some View {
        if editing {
            InlineEditField(label: title, initial: "", placeholder: placeholder ?? title, identifier: identifier + "Field",
                            submitLabel: continues ? .next : .done, selectsAll: false, keepsFocusAfterSave: continues, showsLabel: false,
                            metrics: metrics, focused: $focused, commit: commit) { editing = false }
        } else {
            Button { editing = true } label: {
                HStack(spacing: iconGap) {
                    DSIconView(icon: .add, size: iconSize, color: DS.Color.accentInk)
                    Text(title).dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.accentInk)
                }
                .padding(.trailing, metrics.trailing)
                .frame(maxWidth: .infinity, minHeight: metrics.minHeight, alignment: .leading)
                .overlay(alignment: .top) { if separator { DS.Color.separator.frame(height: DS.Stroke.hairline) } }
                .contentShape(Rectangle())
            }
            .dsPressStyle()
            .accessibilityIdentifier(identifier)
        }
    }
}

/// Row height and trailing inset: settings rows (52, card inset) or a category's subcategory rows.
struct InlineRowMetrics {
    var minHeight = SettingsSpec.row
    var trailing = SettingsSpec.cardInset
    static let settings = InlineRowMetrics()
    static let subcategory = InlineRowMetrics(minHeight: DS.Size.rowSub, trailing: .zero)
}

/// Label left, value right, at the settings row height; two lines at accessibility sizes.
struct InlineEditLayout<Label: View, Value: View>: View {
    var separator: Bool
    var metrics = InlineRowMetrics.settings
    @ViewBuilder var label: () -> Label
    @ViewBuilder var value: () -> Value
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: DS.Space.s4) {
                    label()
                    value().frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.vertical, DS.Space.s8)
            } else {
                HStack(spacing: DS.Space.s8) {
                    label().layoutPriority(1)
                    Spacer(minLength: DS.Space.s8)
                    value()
                }
            }
        }
        .padding(.trailing, metrics.trailing)
        .frame(minHeight: metrics.minHeight)
        .overlay(alignment: .top) { if separator { DS.Color.separator.frame(height: DS.Stroke.hairline) } }
        .contentShape(Rectangle())
    }
}

/// The focused state shared by every inline row: field in place of the value, accent (or warn) border, reason below.
/// Pages that start editing from elsewhere (长按「改名」) show it directly and end it in `end`.
struct InlineEditField: View {
    /// The field has to be first responder before select-all can reach it.
    static let selectAllDelay = 0.05
    let label: String
    let initial: String
    let placeholder: String
    let identifier: String
    let submitLabel: SubmitLabel
    let selectsAll: Bool
    let keepsFocusAfterSave: Bool
    var showsLabel = true
    var metrics = InlineRowMetrics.settings
    let focused: FocusState<Bool>.Binding
    let commit: (String) -> InlineEditOutcome
    let end: () -> Void

    @State private var text = ""
    @State private var problem: String?
    @State private var pulse = 0
    @State private var saved = 0
    @State private var submitting = false
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            InlineEditLayout(separator: false, metrics: metrics) {
                if showsLabel { Text(label).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink) }
            } value: {
                field
            }
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                    .strokeBorder(problem == nil ? DS.Color.accent : DS.Color.warn, lineWidth: DS.Stroke.focus)
                    .padding(.leading, -DS.Space.s8)
                    .padding(.trailing, metrics.trailing - DS.Space.s8)
                    .padding(.vertical, DS.Space.s4)
                    .allowsHitTesting(false)
            }
            .modifier(EntryShake(trigger: pulse))
            if let problem {
                HStack(spacing: DS.Space.s4) {
                    DSIconView(icon: .warning, size: SettingsSpec.problemIcon, color: DS.Color.warnInk)
                    Text(problem).dsText(DS.Font.tSub).foregroundStyle(DS.Color.warnInk)
                }
                .padding(.bottom, DS.Space.s8)
                .accessibilityHidden(true)
                .transition(.opacity)
            }
        }
        .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: problem)
        .sensoryFeedback(DSMotion.Haptic.save, trigger: saved)
        .onAppear {
            text = initial
            focused.wrappedValue = true
            #if os(iOS)
            // Rename rows start with the whole value selected, so typing replaces it.
            if selectsAll && !initial.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + InlineEditField.selectAllDelay) { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
            }
            #endif
        }
        .onChange(of: text) { _, _ in if problem != nil { problem = nil } }
        .onChange(of: focused.wrappedValue) { _, isFocused in
            guard !isFocused else { return }
            if submitting {
                // Return resigns the field; a problem or the add row's next empty field takes it back.
                submitting = false
                if problem != nil || keepsFocusAfterSave { focused.wrappedValue = true; return }
                return
            }
            leave()
        }
    }

    private var field: some View {
        DSRowField(label: label, text: $text, prompt: placeholder,
                   alignment: showsLabel && !typeSize.isAccessibilitySize ? .trailing : .leading,
                   submitLabel: submitLabel, focus: focused, identifier: identifier,
                   onSubmit: submit, onEscape: giveUp)
    }

    /// Return: unchanged or empty restores; a problem stays; a save ends (or opens the next empty field).
    private func submit() {
        submitting = true
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != initial else {
            if keepsFocusAfterSave { submitting = false }
            finish(); return
        }
        switch commit(clean) {
        case .saved:
            saved &+= 1
            if keepsFocusAfterSave { text = "" } else { finish() }
        case .problem(let reason):
            problem = reason; pulse &+= 1
            AccessibilityNotification.Announcement(label + "，" + reason).post()
        case .failed:
            finish()
        }
    }

    /// Leaving the field: a valid change saves; a problem or an empty field restores without a word.
    private func leave() {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty, clean != initial, problem == nil, case .saved = commit(clean) { saved &+= 1 }
        finish()
    }

    private func giveUp() {
        submitting = false
        finish()
    }

    private func finish() {
        problem = nil
        focused.wrappedValue = false
        end()
    }
}

extension AppStore {
    /// Writes one inline row's change. A rule the change breaks (小项已存在…) comes back as the row's
    /// reason instead of an alert; the ledger is tried on a copy first, so nothing half-saves.
    func inlineUpdate(_ reason: String, _ change: (inout Ledger) throws -> Void) -> InlineEditOutcome {
        var probe = ledger.current
        do { try change(&probe) } catch {
            let message = error.localizedDescription
            return .problem(message.hasSuffix("。") ? String(message.dropLast()) : message)
        }
        return update(reason, entryMotion: false, showToast: false, change) ? .saved : .failed
    }
}
