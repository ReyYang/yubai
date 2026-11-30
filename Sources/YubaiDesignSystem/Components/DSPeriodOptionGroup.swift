import SwiftUI

public struct DSPeriodOptionGroup: View {
    public struct Option: Identifiable {
        public let id: String
        public let title: String
        public var range: String? = nil
        public init(id: String, title: String, range: String? = nil) {
            self.id = id
            self.title = title
            self.range = range
        }
    }

    public let options: [Option]
    public let selection: String
    public var rowHeight = OverviewSpec.optionHeight
    public var identifierPrefix = "overviewPeriod_"
    public var onSelect: (String) -> Void = { _ in }

    public var body: some View {
        VStack(spacing: .zero) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let selected = option.id == selection
                Button { onSelect(option.id) } label: {
                    HStack(spacing: OverviewSpec.legendGap) {
                        Text(option.title).dsText(DS.Font.tLabel).fontWeight(selected ? .semibold : .regular)
                        Spacer(minLength: .zero)
                        if let range = option.range {
                            Text(range).dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
                                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        }
                        ZStack {
                            if selected {
                                Circle().fill(DS.Color.accent)
                                Circle().fill(DS.Color.onAccent).frame(width: DS.Space.s8, height: DS.Space.s8)
                            } else {
                                Circle().strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.focus)
                            }
                        }.frame(width: DS.Size.icon, height: DS.Size.icon).accessibilityHidden(true)
                    }.foregroundStyle(DS.Color.ink)
                        .frame(minHeight: rowHeight)
                        .contentShape(Rectangle())
                        .overlay(alignment: .top) {
                            if index > 0 { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                        }
                }.dsPressStyle()
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier(identifierPrefix + option.id)
            }
        }.padding(.horizontal, DS.Space.s16)
            .background(DS.Color.raised)
            .clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.hairline).allowsHitTesting(false))
    }
    public init(options: [Option], selection: String, rowHeight: CGFloat = OverviewSpec.optionHeight, identifierPrefix: String = "overviewPeriod_", onSelect: @escaping (String) -> Void = { _ in }) {
        self.options = options
        self.selection = selection
        self.rowHeight = rowHeight
        self.identifierPrefix = identifierPrefix
        self.onSelect = onSelect
    }
}
