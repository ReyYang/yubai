import SwiftUI

public struct Card<Content: View>: View {
    public enum Style { case standard, list, compact }
    public let content: Content
    public var style: Style
    public var background: Color?
    public init(style: Style = .standard, background: Color? = nil, @ViewBuilder content: () -> Content) {
        self.content = content(); self.style = style; self.background = background
    }
    public var body: some View {
        content.environment(\.yubaiCardContent, true).padding(.horizontal, YubaiSpace.insetCard)
            .padding(.vertical, style == .list ? YubaiSpace.space4 : YubaiSpace.insetCard)
            .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(YubaiColor.label)
            .paperCardSurface(in: RoundedRectangle(cornerRadius: YubaiRadius.card, style: .continuous), background: background)
            .accessibilityElement(children: .contain)
    }
}

/// A single list surface with lazy rows, including large ledgers and matching candidates.
public struct CardRows<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    public let rows: Data
    private let rowSequence: Int
    public var hasLeadingIcon: Bool
    public var rowHeight: CGFloat
    public let content: (Data.Element) -> Row
    public init(_ rows: Data, hasLeadingIcon: Bool = false, rowHeight: CGFloat = YubaiSize.rowDouble, @ViewBuilder content: @escaping (Data.Element) -> Row) {
        self.rows = rows; self.hasLeadingIcon = hasLeadingIcon; self.rowHeight = rowHeight; self.content = content
        var sequence = Hasher()
        sequence.combine(rows.count)
        for row in rows { sequence.combine(row.id) }
        rowSequence = sequence.finalize()
    }
    public var body: some View {
        Card(style: .list) {
            LazyVStack(spacing: YubaiSpace.none) {
                ForEach(rows) { row in
                    // One child per ID lets LazyVStack determine the row count
                    // without constructing every row to inspect the divider.
                    VStack(spacing: YubaiSpace.none) {
                        content(row).frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                        if row.id != rows.last?.id {
                            Rectangle().fill(YubaiColor.separator).frame(height: 1)
                                .padding(.leading, hasLeadingIcon ? YubaiSize.rowTextInset : YubaiSpace.none).accessibilityHidden(true)
                        }
                    }.transition(DSMotion.rowTransition(reduceMotion: reduceMotion))
                }
            }.animation(DSMotion.animation(.layout, reduceMotion: reduceMotion), value: rowSequence)
        }
    }
}
