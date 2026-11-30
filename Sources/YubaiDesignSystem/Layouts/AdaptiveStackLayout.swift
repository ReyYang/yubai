import SwiftUI

/// Reflow the same children using intrinsic widths. A live text-size change
/// never selects a second copy of a control or replaces its native editor.
struct AdaptiveStackLayout: Layout {
    var stacked = false
    var equalWidth = false
    var spreads = false
    public var baseline = false
    public var horizontalSpacing: CGFloat = YubaiSpace.space8
    public var verticalSpacing: CGFloat = YubaiSpace.space4

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(width: proposal.width, subviews: Array(subviews)).size
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangement(width: bounds.width, subviews: Array(subviews))
        for (index, subview) in subviews.enumerated() {
            let frame = result.frames[index]
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(frame.size))
        }
    }
    func arrangement(width proposed: CGFloat?, subviews: [LayoutSubview]) -> (size: CGSize, frames: [CGRect]) {
        guard !subviews.isEmpty else { return (.zero, []) }
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let gaps = horizontalSpacing * CGFloat(subviews.count - 1)
        let natural = equalWidth ? (ideals.map(\.width).max() ?? 0) * CGFloat(subviews.count) + gaps
            : ideals.reduce(gaps) { $0 + $1.width }
        let width = max(0, proposed.flatMap { $0.isFinite ? $0 : nil } ?? (stacked ? ideals.map(\.width).max() ?? 0 : natural))
        if stacked || natural > width + 0.5 {
            var y: CGFloat = 0
            let frames = subviews.map { subview -> CGRect in
                let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
                defer { y += size.height + verticalSpacing }
                return CGRect(x: YubaiSpace.none, y: y, width: width, height: size.height)
            }
            return (CGSize(width: width, height: max(0, y - verticalSpacing)), frames)
        }
        let slot = max(0, (width - gaps) / CGFloat(subviews.count))
        let sizes = subviews.indices.map { index in
            subviews[index].sizeThatFits(ProposedViewSize(width: equalWidth ? slot : ideals[index].width, height: nil))
        }
        let baselines = subviews.indices.map { index in
            baseline ? subviews[index].dimensions(in: ProposedViewSize(width: sizes[index].width, height: nil))[.firstTextBaseline] : 0
        }
        let firstBaseline = baselines.max() ?? 0
        let height = subviews.indices.map { index in
            sizes[index].height + (baseline ? firstBaseline - baselines[index] : 0)
        }.max() ?? 0
        var x: CGFloat = 0
        let frames = subviews.indices.map { index -> CGRect in
            let size = sizes[index]
            let childWidth = equalWidth ? slot : size.width
            let childX = spreads && subviews.count > 1 && index == subviews.count - 1 ? width - childWidth : x
            defer { x += childWidth + horizontalSpacing }
            return CGRect(x: childX, y: baseline ? firstBaseline - baselines[index] : (height - size.height) / 2,
                          width: childWidth, height: size.height)
        }
        return (CGSize(width: width, height: height), frames)
    }
}
