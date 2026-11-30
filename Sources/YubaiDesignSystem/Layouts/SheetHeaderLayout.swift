import SwiftUI

/// The three header children keep their identity when the title moves above
/// the actions. All decisions are local measurement, with no state feedback.
struct SheetHeaderLayout: Layout {
    var stacked: Bool
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(width: proposal.width, subviews: subviews).size
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangement(width: bounds.width, subviews: subviews)
        for (index, subview) in subviews.enumerated() {
            let frame = result.frames[index]
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: frame.width, height: nil))
        }
    }
    private func arrangement(width proposed: CGFloat?, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        guard subviews.count == 3 else { return (.zero, []) }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let side = YubaiSize.sheetHeaderActionWidth
        let hasActions = ideal[0].width > 0 || ideal[2].width > 0
        let reserved = hasActions ? side * 2 : 0
        let width = max(0, proposed.flatMap { $0.isFinite ? $0 : nil } ?? reserved + ideal[1].width)
        func titleSize(at availableWidth: CGFloat) -> CGSize {
            let measured = subviews[1].sizeThatFits(ProposedViewSize(width: availableWidth, height: nil))
            // Give the title its own measured width, centered in its slot.
            // Round outwards, then remeasure at that exact placement width so
            // fractional glyph bounds cannot acquire a smaller wrapping box.
            let placedWidth = min(availableWidth, measured.width.rounded(.up))
            let placed = subviews[1].sizeThatFits(ProposedViewSize(width: placedWidth, height: nil))
            return CGSize(width: placedWidth, height: placed.height)
        }
        if !hasActions {
            let title = titleSize(at: width)
            return (CGSize(width: width, height: title.height), [
                .zero, CGRect(x: (width - title.width) / 2, y: YubaiSpace.none, width: title.width, height: title.height), .zero
            ])
        }
        if !stacked, ideal[0].width <= side, ideal[2].width <= side, ideal[1].width <= width - side * 2 {
            // Measure at the same width used for placement. An unspecified
            // title measurement is only useful for choosing the arrangement;
            // it must never become a height constraint on the wrapping title.
            let title = titleSize(at: width - side * 2)
            let height = max(ideal[0].height, title.height, ideal[2].height)
            return (CGSize(width: width, height: height), [
                CGRect(x: YubaiSpace.none, y: (height - ideal[0].height) / 2, width: ideal[0].width, height: ideal[0].height),
                CGRect(x: (width - title.width) / 2, y: (height - title.height) / 2, width: title.width, height: title.height),
                CGRect(x: width - ideal[2].width, y: (height - ideal[2].height) / 2, width: ideal[2].width, height: ideal[2].height)
            ])
        }
        let title = titleSize(at: width)
        let y = title.height + YubaiSpace.space4
        if ideal[0].width + ideal[2].width + YubaiSpace.space8 <= width {
            let actionsHeight = max(ideal[0].height, ideal[2].height)
            return (CGSize(width: width, height: y + actionsHeight), [
                CGRect(x: YubaiSpace.none, y: y + (actionsHeight - ideal[0].height) / 2, width: ideal[0].width, height: ideal[0].height),
                CGRect(x: (width - title.width) / 2, y: YubaiSpace.none, width: title.width, height: title.height),
                CGRect(x: width - ideal[2].width, y: y + (actionsHeight - ideal[2].height) / 2, width: ideal[2].width, height: ideal[2].height)
            ])
        }
        let cancel = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let action = subviews[2].sizeThatFits(ProposedViewSize(width: width, height: nil))
        return (CGSize(width: width, height: y + cancel.height + YubaiSpace.space8 + action.height), [
            CGRect(x: (width - cancel.width) / 2, y: y, width: cancel.width, height: cancel.height),
            CGRect(x: (width - title.width) / 2, y: YubaiSpace.none, width: title.width, height: title.height),
            CGRect(x: (width - action.width) / 2, y: y + cancel.height + YubaiSpace.space8, width: action.width, height: action.height)
        ])
    }
}
