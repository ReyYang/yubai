import SwiftUI

/// A toggle is one full row, including the space between its label and switch.
/// The native representation preserves Switch semantics and the 0/1 value.
public struct RowToggleStyle: ToggleStyle {
    public func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: YubaiSpace.gapGroup) {
                configuration.label.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("", isOn: configuration.$isOn).labelsHidden().toggleStyle(.switch)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }.frame(minHeight: YubaiSize.rowDouble).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label.frame(minHeight: YubaiSize.rowDouble) }
                    .toggleStyle(.switch).accessibilityElement(children: .combine)
            }
    }
    public init() {}
}
