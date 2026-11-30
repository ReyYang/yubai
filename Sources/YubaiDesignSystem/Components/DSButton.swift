import SwiftUI

public struct DSButton: View {
    public enum Kind { case primary, secondary, text }
    public let title: String
    public var kind: Kind
    public var enabled: Bool
    public var action: () -> Void
    public init(_ title: String, kind: Kind = .primary, enabled: Bool = true, action: @escaping () -> Void) {
        self.title = title; self.kind = kind; self.enabled = enabled; self.action = action
    }
    public var body: some View {
        Button(action: action) {
            Text(title).dsText(kind == .text ? DS.Font.tLabelStrong : DS.Font.tTitle)
                .lineLimit(1)
                .foregroundStyle(kind == .primary ? DS.Color.onAccent : (kind == .text ? DS.Color.accentInk : DS.Color.ink))
                .frame(maxWidth: kind == .text ? nil : .infinity, minHeight: kind == .text ? DS.Size.tapMin : DS.Size.buttonH)
                .padding(.horizontal, DS.Space.s16)
                .dsPill(kind == .primary ? DS.Color.accent : (kind == .secondary ? DS.Color.surface : .clear))
                .opacity(enabled ? 1 : DSInteraction.reducedPressOpacity)
        }.dsPressStyle().disabled(!enabled)
    }
}
