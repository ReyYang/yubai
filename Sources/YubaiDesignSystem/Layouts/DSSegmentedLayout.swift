import SwiftUI

/// DSSegmented's layout. Subview 0 is the track; the rest are the segments.
/// A row of equal segments while every label fits its share of the width; otherwise
/// (or when `forceStacked`) one segment per line, each full width so labels wrap, never shrink.
/// In a row the track keeps its own height, centred on the taller hit targets; stacked, it fills.
struct DSSegmentedLayout: Layout {
    var forceStacked: Bool
    var inset: CGFloat
    var trackHeight: CGFloat?
    /// Segment edges snap to whole pixels, as a stack's would.
    var scale: CGFloat = 1

    struct Arrangement {
        var stacked: Bool
        var size: CGSize
        var frames: [CGRect]
    }

    func arrangement(width proposed: CGFloat?, subviews: Subviews) -> Arrangement {
        let segments = subviews.dropFirst()
        guard !segments.isEmpty else { return Arrangement(stacked: false, size: .zero, frames: []) }
        let ideal = segments.map { $0.sizeThatFits(.unspecified).width }
        let count = CGFloat(segments.count)
        let content = proposed.map { max($0 - 2 * inset, .zero) } ?? (ideal.max() ?? .zero) * count
        let share = content / count
        let stacked = forceStacked || ideal.contains { $0 > share }
        var frames: [CGRect] = []
        if stacked {
            var y = CGFloat.zero
            for segment in segments {
                let height = segment.sizeThatFits(ProposedViewSize(width: content, height: nil)).height
                frames.append(CGRect(x: inset, y: y, width: content, height: height))
                y += height
            }
            return Arrangement(stacked: true, size: CGSize(width: content + 2 * inset, height: y), frames: frames)
        }
        let heights = segments.map { $0.sizeThatFits(ProposedViewSize(width: share, height: nil)).height }
        let height = heights.max() ?? .zero
        func snap(_ x: CGFloat) -> CGFloat { (x * scale).rounded() / scale }
        for index in segments.indices.map({ $0 - segments.startIndex }) {
            let minX = snap(inset + CGFloat(index) * share), maxX = snap(inset + CGFloat(index + 1) * share)
            frames.append(CGRect(x: minX, y: .zero, width: maxX - minX, height: height))
        }
        return Arrangement(stacked: false, size: CGSize(width: content + 2 * inset, height: height), frames: frames)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(width: proposal.width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangement(width: bounds.width, subviews: subviews)
        if let track = subviews.first {
            let height = result.stacked ? bounds.height : min(trackHeight ?? bounds.height, bounds.height)
            track.place(at: CGPoint(x: bounds.minX, y: bounds.midY - height / 2), anchor: .topLeading,
                        proposal: ProposedViewSize(width: bounds.width, height: height))
        }
        for (frame, segment) in zip(result.frames, subviews.dropFirst()) {
            segment.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(frame.size))
        }
    }
}
