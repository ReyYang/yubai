import SwiftUI

extension View {
    /// Apply inside a Button/Menu label, after its visual background, so transparent space is tappable.
    public func yubaiHitTarget(alignment: Alignment = .center) -> some View {
        modifier(MinimumHitTarget(alignment: alignment))
    }
    /// Keeps the glyph on the page edge; the transparent target extends into the page margin.
    func yubaiPageArrowTarget(edge: HorizontalEdge) -> some View {
        frame(width: YubaiSize.pageArrowGlyph, height: YubaiSize.iconButton, alignment: edge == .leading ? .leading : .trailing)
            .yubaiHitTarget()
            .padding(edge == .leading ? .leading : .trailing, -YubaiSize.pageArrowOutset)
    }
}

private struct MinimumHitTarget: ViewModifier {
    @Environment(\.yubaiMinimumTarget) private var minimum
    var alignment: Alignment = .center
    func body(content: Content) -> some View {
        content.frame(minWidth: minimum, minHeight: minimum, alignment: alignment).contentShape(Rectangle())
    }
}
