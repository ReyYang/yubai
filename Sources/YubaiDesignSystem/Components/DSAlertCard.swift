import SwiftUI

public struct DSAlertCard: View {
    public enum Tone { case warning, positive }
    public let title: String
    public var detail = ""
    public var value = ""
    public var tone: Tone = .warning
    public var subtitle: String? = nil
    public var onTap: () -> Void = {}
    public var body: some View {
        Button(action: onTap) {
            if let subtitle {
                HStack(spacing: DS.Space.s12) {
                    VStack(alignment: .leading, spacing: OverviewSpec.alertSubtitleGap) {
                        Text(title).dsText(DS.Font.tLabelStrong).monospacedDigit()
                        Text(subtitle).dsText(DS.Font.tSub).monospacedDigit()
                    }.dsFillWidth()
                    DSIconView(icon: .chevron, size: DS.Space.s16, color: DS.Color.warnInk)
                }
                .foregroundStyle(DS.Color.warnInk)
                .padding(.leading, DS.Space.s16).padding(.trailing, DS.Space.s12)
                .padding(.vertical, OverviewSpec.alertVertical)
                .dsSurface(DS.Color.warnSoft, radius: DS.Radius.m)
            } else {
                singleLine
            }
        }.dsPressStyle()
    }

    private var singleLine: some View {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s8) {
                HStack(spacing: DS.Space.s8) {
                    Text(title).dsText(DS.Font.tLabelStrong).fixedSize()
                    if !detail.isEmpty { Text(detail).dsText(DS.Font.tSub).lineLimit(1) }
                }.dsFillWidth()
                Text(value).dsText(tone == .positive ? DS.Font.nSpine : DS.Font.tLabel).monospacedDigit().fixedSize()
                if tone == .warning {
                    DSIconView(icon: .chevron, size: DS.Font.tCaption.size, color: DS.Color.warnInk)
                }
            }.foregroundStyle(tone == .warning ? DS.Color.warnInk : DS.Color.accentInk)
                .frame(minHeight: tone == .positive ? DS.Size.tapMin : nil)
                .padding(.horizontal, DS.Space.s16).padding(.vertical, tone == .warning ? HomeSpec.formulaTop : 0)
                .background(tone == .warning ? DS.Color.warnSoft : DS.Color.accentSoft)
                .clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous))
    }
    public init(title: String, detail: String = "", value: String = "", tone: Tone = .warning, subtitle: String? = nil, onTap: @escaping () -> Void = {}) {
        self.title = title
        self.detail = detail
        self.value = value
        self.tone = tone
        self.subtitle = subtitle
        self.onTap = onTap
    }
}
