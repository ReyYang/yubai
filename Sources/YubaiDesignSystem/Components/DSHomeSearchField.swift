import SwiftUI

public struct DSHomeSearchField: View {
    @Binding public var text: String
    public var focus: FocusState<Bool>.Binding
    public var onSubmit: () -> Void

    public var body: some View {
        TextField("", text: $text, prompt: Text("问余白 · 搜账单").foregroundStyle(DS.Color.ink3))
            .textFieldStyle(.plain).dsText(DS.Font.tLabel).tint(DS.Color.accent)
            .foregroundStyle(DS.Color.ink).focused(focus).onSubmit(onSubmit)
            .accessibilityLabel("搜账单").accessibilityIdentifier("entriesSearch")
    }
    public init(text: Binding<String>, focus: FocusState<Bool>.Binding, onSubmit: @escaping () -> Void) {
        self._text = text
        self.focus = focus
        self.onSubmit = onSubmit
    }
}
