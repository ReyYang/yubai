import SwiftUI

public struct DSSegmented: View {
    public let options: [String]
    @Binding public var selection: String
    public var width: CGFloat? = HomeSpec.segmentedWidth
    public var identifierPrefix: String? = nil
    /// The small 30 pt control inside a settings row.
    public var compact = false
    @Namespace private var thumb
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var enabled
    public var body: some View {
        let reduceMotion = reduceMotionOverride ?? systemReduceMotion
        let inset = compact ? SettingsSpec.toneInset : DS.Size.segmentedInset
        let height = compact ? SettingsSpec.toneHeight : DS.Size.pillH
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button { selection = option } label: {
                    Text(option).dsText(compact ? DS.Font.tSub : DS.Font.tPill).fontWeight(selection == option ? .semibold : .regular)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        .foregroundStyle(selection == option ? DS.Color.ink : DS.Color.ink3)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, inset)
                        .frame(minHeight: height)
                        .background {
                            if selection == option {
                                RoundedRectangle(cornerRadius: DS.Radius.s - DS.Size.segmentedInset, style: .continuous)
                                    .fill(DS.Color.selected).dsShadow(DS.Shadow.near)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                                    .padding(.vertical, inset)
                            }
                        }.frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.dsPressStyle().accessibilityAddTraits(selection == option ? .isSelected : [])
                    .accessibilityIdentifier(identifierPrefix.map { $0 + option } ?? "")
            }
        }.padding(.horizontal, inset)
            .background {
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous).fill(DS.Color.surface).frame(height: height)
            }
            .frame(width: typeSize.isAccessibilitySize ? nil : width)
            .animation(enabled ? DSMotion.animation(.control, reduceMotion: reduceMotion) : nil, value: selection)
            .sensoryFeedback(DSMotion.Haptic.toggle, trigger: selection)
    }
    public init(options: [String], selection: Binding<String>, width: CGFloat? = HomeSpec.segmentedWidth, identifierPrefix: String? = nil, compact: Bool = false) {
        self.options = options
        self._selection = selection
        self.width = width
        self.identifierPrefix = identifierPrefix
        self.compact = compact
    }
}
