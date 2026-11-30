import SwiftUI

/// Short choices share a row only when their intrinsic labels fit. Longer
/// choices stack and wrap, preserving both the font and the full hit target.
public struct Segmented<Value: Hashable>: View {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.yubaiMinimumTarget) private var minimum
    @Namespace private var selectionNamespace
    public let choices: [(Value, String)]
    @Binding public var selection: Value
    public var identifier: ((Value) -> String)? = nil
    public var background = YubaiColor.card
    public var body: some View {
        SegmentedLayout(stacked: textSize.isAccessibilitySize && choices.contains(where: { $0.1.count > 3 }),
                        segmentCount: choices.count) {
            // Keep the sliding/fading surface out of the audited Button label.
            // Stable slots also preserve the reduced-motion crossfade without
            // moving a persistent surface between the controls.
            ForEach(choices.indices, id: \.self) { index in
                ZStack {
                    if choices[index].0 == selection { selectedSurface }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
            ForEach(choices.indices, id: \.self) { index in
                segment(choices[index].0, title: choices[index].1)
            }
        }.padding(YubaiSpace.space4)
            .background(background, in: RoundedRectangle(cornerRadius: YubaiRadius.row, style: .continuous))
            .animation(DSMotion.animation(.control, reduceMotion: reduceMotion, property: .opacity), value: selection)
    }
    private func segment(_ value: Value, title: String) -> some View {
        let on = selection == value
        return Button { selection = value } label: {
            // Keep row geometry off the Text leaf: it wraps at the proposed
            // width and grows independently of the button's minimum target.
            VStack(spacing: YubaiSpace.none) {
                Text(title).yubaiFont(YubaiFont.row, weight: on ? .semibold : .regular)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
            }.yubaiTextLineBox(YubaiFont.row)
                .padding(.horizontal, YubaiSpace.space8).padding(.vertical, YubaiSpace.space8)
                .foregroundStyle(on ? YubaiColor.label : YubaiColor.labelSecondary)
                .frame(maxWidth: .infinity, minHeight: minimum)
                .contentShape(RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous))
        }.buttonStyle(PressButtonStyle()).accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier(identifier?(value) ?? "")
    }
    @ViewBuilder private var selectedSurface: some View {
        if reduceMotion { RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous).fill(YubaiColor.raised) }
        else { RoundedRectangle(cornerRadius: YubaiRadius.control, style: .continuous).fill(YubaiColor.raised).matchedGeometryEffect(id: "selection", in: selectionNamespace) }
    }
    public init(choices: [(Value, String)], selection: Binding<Value>, identifier: ((Value) -> String)? = nil, background: Color = YubaiColor.card) {
        self.choices = choices
        self._selection = selection
        self.identifier = identifier
        self.background = background
    }
}
