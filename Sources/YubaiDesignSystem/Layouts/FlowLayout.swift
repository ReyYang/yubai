import SwiftUI

public struct FlowLayout: Layout {
    public var centered = true

    private struct Row {
        var cells: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(CGFloat.zero) { $0 + $1.height }
        let gaps = DS.Space.s8 * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height + gaps)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = centered ? bounds.midX - row.width * EntrySpec.midpoint : bounds.minX
            for cell in row.cells {
                subviews[cell.index].place(at: CGPoint(x: x, y: y + (row.height - cell.size.height) * EntrySpec.midpoint),
                                           anchor: .topLeading, proposal: ProposedViewSize(cell.size))
                x += cell.size.width + DS.Space.s8
            }
            y += row.height + DS.Space.s8
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let ideal = subviews[index].sizeThatFits(.unspecified)
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: min(width, ideal.width), height: nil))
            if !row.cells.isEmpty && row.width + DS.Space.s8 + size.width > width {
                rows.append(row)
                row = Row()
            }
            if !row.cells.isEmpty { row.width += DS.Space.s8 }
            row.cells.append((index, size))
            row.width += size.width
            row.height = max(row.height, size.height)
        }
        if !row.cells.isEmpty { rows.append(row) }
        return rows
    }
    public init(centered: Bool = true) {
        self.centered = centered
    }
}
