import SwiftUI

public struct DSDayHeader: View {
    public let title: String
    public let total: String
    public var today = false
    public var first = true

    public var body: some View {
        // The total never breaks or truncates: when it doesn't fit beside the day it drops under it.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HomeSpec.gap6) {
                dayTitle
                Spacer(minLength: DS.Space.s8)
                totalText
            }
            VStack(alignment: .leading, spacing: DS.Space.s4) {
                HStack(spacing: HomeSpec.gap6) { dayTitle }
                totalText.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }.padding(.top, first ? DS.Space.s8 : DS.Space.s20)
            .padding(.bottom, DS.Space.s4)
            .frame(minHeight: first ? DS.Size.chipH : DS.Size.tapMin)
            .dsFillWidth().accessibilityElement(children: .combine)
    }
    @ViewBuilder private var dayTitle: some View {
        if today { Circle().fill(DS.Color.accent).frame(width: HomeSpec.gap6, height: HomeSpec.gap6) }
        Text(title).dsText(DS.Font.tSubStrong).foregroundStyle(today ? DS.Color.accentInk : DS.Color.ink)
    }

    private var totalText: some View {
        Text(total).dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
            .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
    }

    public init(title: String, total: String, today: Bool = false, first: Bool = true) {
        self.title = title
        self.total = total
        self.today = today
        self.first = first
    }
}
