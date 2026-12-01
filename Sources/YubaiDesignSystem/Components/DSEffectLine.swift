import SwiftUI
import YubaiCore

public struct DSEffectLine: View {
    public let effect: EntryEffect

    public var body: some View {
        Text(effect.text)
            .dsText(DS.Font.tSub).monospacedDigit()
            .foregroundStyle(effect.warning ? DS.Color.warnInk : DS.Color.ink3)
            .lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity)
    }
    public init(effect: EntryEffect) {
        self.effect = effect
    }
}
