import SwiftUI

private struct NativeRowsHeight: PreferenceKey {
    static let defaultValue: [AnyHashable: CGFloat] = [:]
    static func reduce(value: inout [AnyHashable: CGFloat], nextValue: () -> [AnyHashable: CGFloat]) { value.merge(nextValue(), uniquingKeysWith: { _, new in new }) }
}

/// A self-sizing native List provides swipe actions inside an existing paper card.
public struct NativeCardRows<Item: Identifiable, Row: View>: View where Item.ID: Hashable {
    public let items: [Item]
    @ViewBuilder public var row: (Item) -> Row
    @State private var heights: [AnyHashable: CGFloat] = [:]
    @ScaledMetric private var estimatedHeight: CGFloat = YubaiSize.rowEstimate
    public init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) { self.items = items; self.row = row }
    public var body: some View {
        List(items) { item in
            row(item).fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, YubaiSpace.space4)
                .background { GeometryReader { geometry in Color.clear.preference(key: NativeRowsHeight.self, value: [AnyHashable(item.id): geometry.size.height]) } }
                .listRowInsets(EdgeInsets(top: YubaiSpace.none, leading: YubaiSpace.space16, bottom: YubaiSpace.none, trailing: YubaiSpace.space16))
                .listRowBackground(YubaiColor.paperSheet).listRowSeparatorTint(YubaiColor.separator)
        }.listStyle(.plain).scrollContentBackground(.hidden).scrollDisabled(true)
            .frame(height: items.reduce(CGFloat(0)) { $0 + max(44, heights[AnyHashable($1.id)] ?? estimatedHeight) })
            .clipShape(RoundedRectangle(cornerRadius: YubaiRadius.card, style: .continuous))
            .paperCardSurface(in: RoundedRectangle(cornerRadius: YubaiRadius.card, style: .continuous))
            .deferredPreferenceChange(NativeRowsHeight.self) { value in if value != heights { heights = value } }
    }
}
