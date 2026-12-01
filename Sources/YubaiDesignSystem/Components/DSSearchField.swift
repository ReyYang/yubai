import SwiftUI

/// A search box at the top of a list: search glyph, `surface`, radius-s continuous.
public struct DSSearchField: View {
    public let title: String
    @Binding public var text: String
    public var identifier: String? = nil

    public var body: some View {
        HStack(spacing: DS.Space.s8) {
            DSIconView(icon: .search, size: DS.Space.s16, color: DS.Color.ink3)
            TextField("", text: $text, prompt: Text(title).foregroundStyle(DS.Color.ink3))
                .textFieldStyle(.plain).dsText(DS.Font.tLabel).tint(DS.Color.accent).foregroundStyle(DS.Color.ink)
                .accessibilityLabel(title).accessibilityIdentifier(identifier ?? "")
        }
        // Never below the 44 pt target; grows with Dynamic Type.
        .padding(.horizontal, DS.Space.s12).padding(.vertical, DS.Space.s8)
        .frame(minHeight: max(SettingsSpec.searchHeight, DS.Size.tapMin))
        .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
    }

    public init(title: String, text: Binding<String>, identifier: String? = nil) {
        self.title = title
        self._text = text
        self.identifier = identifier
    }
}
