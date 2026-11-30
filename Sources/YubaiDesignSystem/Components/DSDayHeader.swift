import SwiftUI

public struct DSDayHeader: View {
    public let title: String
    public let total: String
    public var today = false
    public var first = true

    public var body: some View {
        HStack(spacing: HomeSpec.gap6) {
            if today { Circle().fill(DS.Color.accent).frame(width: HomeSpec.gap6, height: HomeSpec.gap6) }
            Text(title).dsText(DS.Font.tSubStrong).foregroundStyle(today ? DS.Color.accentInk : DS.Color.ink)
            Spacer(minLength: DS.Space.s8)
            Text(total).dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
        }.padding(.top, first ? DS.Space.s8 : DS.Space.s20)
            .padding(.bottom, DS.Space.s4)
            .frame(minHeight: first ? DS.Size.chipH : DS.Size.tapMin)
            .dsFillWidth().accessibilityElement(children: .combine)
    }
    public init(title: String, total: String, today: Bool = false, first: Bool = true) {
        self.title = title
        self.total = total
        self.today = today
        self.first = first
    }
}
