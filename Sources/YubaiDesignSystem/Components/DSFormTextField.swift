import SwiftUI

/// A bare form field drawn into a card row: the type, the ink and the caret are the system's;
/// focus, submit and size go on from the caller, so a form can move focus field to field.
public struct DSFormTextField: View {
    /// What VoiceOver calls the field.
    public let label: String
    public let prompt: String
    @Binding public var text: String
    public var font: DS.TextStyle
    public var weight: Font.Weight? = nil
    /// The decimal pad, tabular figures and trailing alignment of an amount.
    public var amount = false
    public var identifier: String

    public var body: some View {
        TextField(label, text: $text, prompt: Text(prompt).foregroundStyle(DS.Color.ink3))
            .dsText(font)
            .fontWeight(weight)
            .monospacedDigit()
            .multilineTextAlignment(amount ? .trailing : .leading)
            .lineLimit(1)
            .textFieldStyle(.plain)
            .foregroundStyle(DS.Color.ink)
            .tint(DS.Color.accent)
            #if os(iOS)
            .keyboardType(amount ? .decimalPad : .default)
            #endif
            .accessibilityIdentifier(identifier)
    }

    public init(label: String, prompt: String, text: Binding<String>, font: DS.TextStyle, weight: Font.Weight? = nil, amount: Bool = false, identifier: String) {
        self.label = label
        self.prompt = prompt
        self._text = text
        self.font = font
        self.weight = weight
        self.amount = amount
        self.identifier = identifier
    }
}
