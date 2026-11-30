import SwiftUI

/// Opaque at the header/bar edge, transparent toward the scroll content.
public struct PageFade: View {
    public enum Edge: Equatable { case top, bottom }
    public let edge: Edge
    public var body: some View {
        LinearGradient(colors: edge == .top ? [YubaiColor.canvas, YubaiColor.canvas.opacity(0)] : [YubaiColor.canvas.opacity(0), YubaiColor.canvas],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: edge == .top ? YubaiSize.pageFadeTop : YubaiSize.pageFadeBottom).allowsHitTesting(false).accessibilityHidden(true)
    }
    public init(edge: Edge) {
        self.edge = edge
    }
}
