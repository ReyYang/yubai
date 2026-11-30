import SwiftUI

/// Fades a scroll viewport's own pixels at its edges, revealing whatever paper
/// lies beneath. Unlike a canvas-coloured PageFade, it cannot draw a band over
/// the lit paper or the bamboo shadow.
public struct ScrollEdgeMask: View {
    public var fadesTop: Bool
    public var fadesBottom: Bool
    public var body: some View {
        VStack(spacing: YubaiSpace.none) {
            LinearGradient(colors: [Color.black.opacity(fadesTop ? 0 : 1), Color.black], startPoint: .top, endPoint: .bottom)
                .frame(height: YubaiSize.pageFadeTop)
            Color.black
            LinearGradient(colors: [Color.black, Color.black.opacity(fadesBottom ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: YubaiSize.pageFadeBottom)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
    public init(fadesTop: Bool, fadesBottom: Bool) {
        self.fadesTop = fadesTop
        self.fadesBottom = fadesBottom
    }
}
