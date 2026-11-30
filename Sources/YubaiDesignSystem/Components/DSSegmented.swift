import SwiftUI

/// The one segmented control. At accessibility text sizes, choices with long labels
/// stack and wrap instead of shrinking, keeping the font and the full hit target.
public struct DSSegmented<Value: Hashable>: View {
    public let choices: [(Value, String)]
    @Binding public var selection: Value
    public var width: CGFloat? = HomeSpec.segmentedWidth
    public var identifier: ((Value) -> String)? = nil
    /// The small 30 pt control inside a settings row.
    public var compact = false
    @Namespace private var thumb
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.dsAnimationsEnabled) private var enabled

    private var stacked: Bool {
        typeSize.isAccessibilitySize && choices.contains { $0.1.count > DSLayout.segmentedStackLabel }
    }

    public var body: some View {
        let inset = compact ? SettingsSpec.toneInset : DS.Size.segmentedInset
        // At accessibility sizes the text outgrows the 34 pt track: track and segments grow from the 44 pt target.
        let large = typeSize.isAccessibilitySize
        let height = large ? DS.Size.tapMin : compact ? SettingsSpec.toneHeight : DS.Size.pillH
        let layout = stacked ? AnyLayout(VStackLayout(spacing: .zero)) : AnyLayout(HStackLayout(spacing: .zero))
        layout {
            ForEach(choices.indices, id: \.self) { index in
                segment(choices[index].0, title: choices[index].1, inset: inset, height: height)
            }
        }
        .padding(.horizontal, inset)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous).fill(DS.Color.surface)
                .frame(height: large ? nil : height)
        }
        .frame(width: large ? nil : width)
        .animation(enabled ? DSMotion.animation(.control, reduceMotion: reduceMotion) : nil, value: selection)
        .sensoryFeedback(DSMotion.Haptic.toggle, trigger: selection)
    }

    private func segment(_ value: Value, title: String, inset: CGFloat, height: CGFloat) -> some View {
        let on = selection == value
        return Button { selection = value } label: {
            label(title, on: on)
                .foregroundStyle(on ? DS.Color.ink : DS.Color.ink3)
                .frame(maxWidth: .infinity)
                .padding(.vertical, inset)
                .frame(minHeight: height)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: DS.Radius.s - DS.Size.segmentedInset, style: .continuous)
                            .fill(DS.Color.selected).dsShadow(DS.Shadow.near)
                            .matchedGeometryEffect(id: "thumb", in: thumb)
                            .padding(.vertical, inset)
                    }
                }.frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
        }.dsPressStyle().accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier(identifier?(value) ?? "")
    }

    @ViewBuilder private func label(_ title: String, on: Bool) -> some View {
        let text = Text(title).dsText(compact ? DS.Font.tSub : DS.Font.tPill).fontWeight(on ? .semibold : .regular)
        if stacked {
            text.lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DS.Space.s8).padding(.vertical, DS.Space.s4)
        } else {
            text.lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
        }
    }

    public init(choices: [(Value, String)], selection: Binding<Value>, width: CGFloat? = HomeSpec.segmentedWidth,
                identifier: ((Value) -> String)? = nil, compact: Bool = false) {
        self.choices = choices
        self._selection = selection
        self.width = width
        self.identifier = identifier
        self.compact = compact
    }
}

extension DSSegmented where Value == String {
    /// Choices whose value is their own label.
    public init(options: [String], selection: Binding<String>, width: CGFloat? = HomeSpec.segmentedWidth,
                identifierPrefix: String? = nil, compact: Bool = false) {
        self.init(choices: options.map { ($0, $0) }, selection: selection, width: width,
                  identifier: identifierPrefix.map { prefix in { prefix + $0 } }, compact: compact)
    }
}
