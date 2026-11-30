import SwiftUI

public struct DSAskBar: View {
    public var onAsk: () -> Void = {}
    public var body: some View {
        Button(action: onAsk) {
            HStack(spacing: DS.Space.s8) {
                DSIconView(icon: .search, size: DS.Size.brandTile, color: DS.Color.ink3)
                Text("问余白 · 搜账单").dsText(DS.Font.tLabel).lineLimit(1).dsFillWidth()
            }.foregroundStyle(DS.Color.ink3)
                .padding(.horizontal, DS.Space.s16)
                .frame(minHeight: DS.Size.askH)
                .dsPill(DS.Color.raised)
                .overlay(Capsule(style: .continuous).strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.hairline))
        }.dsPressStyle().accessibilityIdentifier("openLedgerSearch")
    }
    public init(onAsk: @escaping () -> Void = {}) {
        self.onAsk = onAsk
    }
}
