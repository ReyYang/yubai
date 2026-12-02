import SwiftUI

/// The one segmented control. Choices whose labels do not fit their share of the row stack,
/// one per line, and wrap instead of shrinking, keeping the font and the full hit target.
public struct DSSegmented<Value: Hashable>: View {
    public let choices: [(Value, String)]
    @Binding public var selection: Value
    public var width: CGFloat? = HomeSpec.segmentedWidth
    public var identifier: ((Value) -> String)? = nil
    /// The small 30 pt control inside a settings row.
    public var compact = false
    /// Choices that cannot be picked right now: dimmed and off for touch, VoiceOver and keyboards.
    public var disabled: [Value] = []
    @Namespace private var thumb
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.dsAnimationsEnabled) private var enabled

    /// At accessibility sizes long labels stack even when they would squeeze into a row.
    private var forceStacked: Bool {
        typeSize.isAccessibilitySize && choices.contains { $0.1.count > DSLayout.segmentedStackLabel }
    }

    public var body: some View {
        let inset = compact ? SettingsSpec.toneInset : DS.Size.segmentedInset
        // At accessibility sizes the text outgrows the 34 pt track: track and segments grow from the 44 pt target.
        let large = typeSize.isAccessibilitySize
        let height = large ? DS.Size.tapMin : compact ? SettingsSpec.toneHeight : DS.Size.pillH
        DSSegmentedLayout(forceStacked: forceStacked, inset: inset, trackHeight: large ? nil : height, scale: displayScale) {
            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous).fill(DS.Color.surface)
            ForEach(choices.indices, id: \.self) { index in
                segment(choices[index].0, title: choices[index].1, inset: inset, height: height)
            }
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
            .opacity(disabled.contains(value) ? SettingsSpec.disabledOpacity : 1)
            .disabled(disabled.contains(value))
            .accessibilityIdentifier(identifier?(value) ?? "")
    }

    /// One line whenever the layout keeps a row (it only does when the label fits); stacked, it wraps.
    private func label(_ title: String, on: Bool) -> some View {
        Text(title).dsText(compact ? DS.Font.tSub : DS.Font.tPill).fontWeight(on ? .semibold : .regular)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    public init(choices: [(Value, String)], selection: Binding<Value>, width: CGFloat? = HomeSpec.segmentedWidth,
                identifier: ((Value) -> String)? = nil, compact: Bool = false, disabled: [Value] = []) {
        self.choices = choices
        self.disabled = disabled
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
