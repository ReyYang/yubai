import SwiftUI

public struct DSInlineTextField: View {
    public let title: String
    @Binding public var text: String
    public var decimal = false
    public var autoFocus = true
    public var secure = false
    public var embedded = false
    var previewCaretSize: CGSize?
    /// A quiet glyph before the text, e.g. 用途's pen.
    public var icon: DS.Icon? = nil
    public var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool

    public var body: some View {
        Group {
            if embedded {
                field.dsText(DS.Font.tPill)
                    .overlay(alignment: .leading) {
                        if let previewCaretSize, !focused, !text.isEmpty {
                            HStack(spacing: DS.Space.s4) {
                                Text(text).dsText(DS.Font.tPill).hidden()
                                Capsule(style: .continuous).fill(DS.Color.accent)
                                    .frame(width: previewCaretSize.width, height: previewCaretSize.height)
                            }
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                    }
            } else {
                HStack(spacing: DS.Space.s8) {
                    if let icon { icon.view(size: DS.Font.tLabel.size, color: DS.Color.ink3) }
                    field.dsText(DS.Font.tBody)
                }
                    .padding(.horizontal, DS.Space.s12)
                    .frame(minHeight: DS.Size.tapMin)
                    .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                    .overlay {
                        if focused {
                            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                                .strokeBorder(DS.Color.accent, lineWidth: DS.Stroke.focus)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
        .onAppear { if autoFocus { focused = true } }
    }

    private var field: some View {
        let prompt = Text(title).foregroundStyle(DS.Color.ink3)
        return Group {
            if secure {
                SecureField("", text: $text, prompt: prompt)
            } else {
                TextField("", text: $text, prompt: prompt)
            }
        }
            .accessibilityLabel(title)
            #if os(iOS)
            .keyboardType(decimal ? .decimalPad : .default)
            #endif
            .tint(DS.Color.accent)
            .textFieldStyle(.plain)
            .foregroundStyle(DS.Color.ink)
            .focused($focused)
            .onSubmit(onSubmit)
    }
    public init(title: String, text: Binding<String>, decimal: Bool = false, autoFocus: Bool = true, secure: Bool = false, embedded: Bool = false, previewCaretSize: CGSize? = nil, icon: DS.Icon? = nil, onSubmit: @escaping () -> Void = {}) {
        self.title = title
        self._text = text
        self.decimal = decimal
        self.autoFocus = autoFocus
        self.secure = secure
        self.embedded = embedded
        self.previewCaretSize = previewCaretSize
        self.icon = icon
        self.onSubmit = onSubmit
    }
}

extension View {
    /// `accessibilityFocused` when a binding is given; the same view otherwise.
    @ViewBuilder public func dsAccessibilityFocus(_ focus: AccessibilityFocusState<Bool>.Binding?) -> some View {
        if let focus { accessibilityFocused(focus) } else { self }
    }
}
