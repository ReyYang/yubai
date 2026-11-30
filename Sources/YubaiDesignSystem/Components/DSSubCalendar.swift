import SwiftUI

public struct DSSubCalendar: View {
    public struct Day: Identifiable {
        public let number: Int
        public var brand: String? = nil
        public var color: Color = DS.Color.accent
        public var id: Int { number }
        public init(number: Int, brand: String? = nil, color: Color = DS.Color.accent) {
            self.number = number
            self.brand = brand
            self.color = color
        }
    }
    public let days: [Day]
    var leadingEmptyDays = 0
    public var onSelect: (Int) -> Void = { _ in }
    public var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.s4), count: DSLayout.weekdays), spacing: DS.Space.s4) {
            ForEach(-max(0, leadingEmptyDays)..<0, id: \.self) { _ in Color.clear.frame(height: DS.Size.tapMin) }
            ForEach(days) { day in
                Button { onSelect(day.number) } label: {
                    VStack(spacing: DS.Size.segmentedInset) {
                        Text("\(day.number)").dsText(DS.Font.tSub).monospacedDigit()
                        if let brand = day.brand {
                            Text(brand).dsText(DS.Font.tTab).foregroundStyle(DS.Color.onAccent)
                                .frame(width: DS.Size.brandTile, height: DS.Size.brandTile)
                                .dsSurface(day.color, radius: DS.Radius.xs)
                        }
                    }.foregroundStyle(DS.Color.ink).frame(maxWidth: .infinity, minHeight: DS.Size.tapMin, alignment: .top)
                        .background(day.brand == nil ? .clear : DS.Color.surface)
                        .clipShape(.rect(cornerRadius: DS.Radius.s, style: .continuous))
                }.dsPressStyle().accessibilityLabel("\(day.number) 日\(day.brand.map { " · " + $0 } ?? "")")
            }
        }.padding(DS.Space.s12).background(DS.Color.raised).clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous))
    }
    public init(days: [Day], leadingEmptyDays: Int = 0, onSelect: @escaping (Int) -> Void = { _ in }) {
        self.days = days
        self.leadingEmptyDays = leadingEmptyDays
        self.onSelect = onSelect
    }
}
