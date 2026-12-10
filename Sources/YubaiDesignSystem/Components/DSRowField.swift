import SwiftUI

/// YHU-18 行内编辑行的输入框: the bare field that takes a row's value in place. The row around it
/// (label, border, reason) belongs to the page; this keeps every inline field the same type, tint,
/// Return key and Escape handling.
public struct DSRowField: View {
    public let label: String
    @Binding public var text: String
    public let prompt: String
    public var font: DS.TextStyle
    public var alignment: TextAlignment
    public var submitLabel: SubmitLabel
    /// Keys and codes: no capitals, no corrections.
    public var plain: Bool
    public let focus: FocusState<Bool>.Binding
    public let identifier: String
    public var onSubmit: () -> Void
    public var onEscape: () -> Void

    public init(label: String, text: Binding<String>, prompt: String,
                font: DS.TextStyle = DS.Font.tBody, alignment: TextAlignment = .leading, submitLabel: SubmitLabel = .done,
                plain: Bool = false, focus: FocusState<Bool>.Binding, identifier: String,
                onSubmit: @escaping () -> Void = {}, onEscape: @escaping () -> Void = {}) {
        self.label = label; self._text = text; self.prompt = prompt
        self.font = font; self.alignment = alignment; self.submitLabel = submitLabel; self.plain = plain
        self.focus = focus; self.identifier = identifier; self.onSubmit = onSubmit; self.onEscape = onEscape
    }

    public var body: some View {
        field
            .dsText(font)
            .multilineTextAlignment(alignment)
            .foregroundStyle(DS.Color.ink)
            .tint(DS.Color.accent)
            .textFieldStyle(.plain)
            .submitLabel(submitLabel)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(plain ? .never : .sentences)
            #endif
            .focused(focus)
            .onSubmit(onSubmit)
            .onKeyPress(.escape) { onEscape(); return .handled }
            .accessibilityLabel(label)
            .accessibilityAction(.escape, onEscape)
            .accessibilityIdentifier(identifier)
    }

    private var field: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(DS.Color.ink3))
    }
}
