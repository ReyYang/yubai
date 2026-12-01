import SwiftUI

/// The plain search input used inside a search capsule (home, quick-capture merchants).
public struct DSHomeSearchField: View {
    @Binding public var text: String
    public var focus: FocusState<Bool>.Binding
    public var prompt: String
    public var label: String
    public var identifier: String
    public var onSubmit: () -> Void

    public var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(DS.Color.ink3))
            .textFieldStyle(.plain).dsText(DS.Font.tLabel).tint(DS.Color.accent)
            .foregroundStyle(DS.Color.ink).focused(focus).onSubmit(onSubmit)
            .accessibilityLabel(label).accessibilityIdentifier(identifier)
    }
    public init(text: Binding<String>, focus: FocusState<Bool>.Binding, prompt: String = "问余白 · 搜账单",
                label: String = "搜账单", identifier: String = "entriesSearch", onSubmit: @escaping () -> Void = {}) {
        self._text = text
        self.focus = focus
        self.prompt = prompt
        self.label = label
        self.identifier = identifier
        self.onSubmit = onSubmit
    }
}
