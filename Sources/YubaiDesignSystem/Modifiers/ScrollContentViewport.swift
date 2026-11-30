import SwiftUI

public struct ScrollContentViewport: ViewModifier {
    public func body(content: Content) -> some View {
        // The parent owns this slot. GeometryReader has already respected its
        // safe area; native navigation retains its under-bar scroll edge.
        GeometryReader { slot in
            content.frame(width: slot.size.width, height: slot.size.height)
                .clipped().contentShape(Rectangle())
        }
    }
    public init() {}
}

extension View {
    /// A real sibling slot, so the scroll view's frame and its AX viewport end
    /// above the controls instead of merely receiving a safe-area content inset.
    public func fixedBottomBar<Bar: View>(spacing: CGFloat = YubaiSpace.none, @ViewBuilder content bar: () -> Bar) -> some View {
        VStack(spacing: spacing) {
            self.frame(maxWidth: .infinity, maxHeight: .infinity).modifier(ScrollContentViewport())
            bar().fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .accessibilityElement(children: .contain).accessibilityIdentifier("fixedBottomBar")
        }
    }
}
