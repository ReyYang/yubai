import SwiftUI

/// 问余白's field: Return sends.
public struct DSAskField: View {
    @Binding public var text: String
    public var focus: FocusState<Bool>.Binding
    public var onSubmit: () -> Void

    public var body: some View {
        TextField("", text: $text, prompt: Text("问余白").foregroundStyle(DS.Color.ink3))
            .textFieldStyle(.plain).dsText(DS.Font.tLabel).tint(DS.Color.accent)
            .foregroundStyle(DS.Color.ink).focused(focus).submitLabel(.send).onSubmit(onSubmit)
            .accessibilityLabel("问余白").accessibilityIdentifier("askInput")
    }
    public init(text: Binding<String>, focus: FocusState<Bool>.Binding, onSubmit: @escaping () -> Void) {
        self._text = text
        self.focus = focus
        self.onSubmit = onSubmit
    }
}
