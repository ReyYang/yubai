import SwiftUI
import YubaiCore

public struct DSEffectLine: View {
    public let effect: EntryEffect
    public var hidesAmount = false

    public var body: some View {
        Text(effect.displayText(hidesAmount: hidesAmount))
            .dsText(DS.Font.tSub).monospacedDigit()
            .foregroundStyle(effect.warning ? DS.Color.warnInk : DS.Color.ink3)
            .lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(hidesAmount ? "连带影响" : effect.text)
            .accessibilityValue(hidesAmount ? "金额已隐藏" : "")
    }
    public init(effect: EntryEffect, hidesAmount: Bool = false) {
        self.effect = effect
        self.hidesAmount = hidesAmount
    }
}
