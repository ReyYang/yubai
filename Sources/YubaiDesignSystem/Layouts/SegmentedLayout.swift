import SwiftUI

/// Decorations are siblings, outside every Button's composite accessibility
/// label. They never determine the control's size or constrain its text.
struct SegmentedLayout: Layout {
    var stacked: Bool
    var segmentCount: Int
    private var contentLayout: AdaptiveStackLayout {
        AdaptiveStackLayout(stacked: stacked, equalWidth: true,
                            horizontalSpacing: YubaiSpace.space4, verticalSpacing: YubaiSpace.space4)
    }
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        contentLayout.arrangement(width: proposal.width, subviews: Array(subviews.dropFirst(segmentCount))).size
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let buttons = Array(subviews.dropFirst(segmentCount))
        let result = contentLayout.arrangement(width: bounds.width, subviews: buttons)
        for (index, surface) in subviews.prefix(segmentCount).enumerated() {
            let frame = result.frames[index]
            surface.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(frame.size))
        }
        for (index, button) in buttons.enumerated() {
            let frame = result.frames[index]
            button.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                         proposal: ProposedViewSize(width: frame.width, height: nil))
        }
    }
}
