import SwiftUI

/// A stationary page surface. Data and card contents never receive this light.
public struct PaperCanvas: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    public var showsBamboo = false
    public var bambooTrigger = 0
    public var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                artwork(in: geometry.size).accessibilityHidden(true)
                #if DEBUG && targetEnvironment(simulator) && os(iOS)
                if DSUITestHooks.isScripted, let paperSurface = DSUITestHooks.paperSurface {
                    // A sized native peer IN FRONT of the opaque drawing. A
                    // secondary background behind that drawing can be culled
                    // or have an empty host while the actual paper stays visible.
                    paperSurface(showsBamboo && !reduceTransparency
                        ? BambooRasterCache.Key(scheme: scheme, scale: displayScale).identifier : nil)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
                #endif
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.ignoresSafeArea().allowsHitTesting(false)
            // The surface always exists. A cache miss leaves BambooShadow's
            // conditional image empty, so it must not own its startup task.
            .task(id: showsBamboo ? BambooRasterCache.Key(scheme: scheme, scale: displayScale) : nil) {
                guard showsBamboo else { return }
                await BambooRasterCache.shared.warm(scheme: scheme, scale: displayScale)
            }
    }
    private func artwork(in size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            YubaiColor.canvas
            if !reduceTransparency {
                // CSS 118°: the gradient line spans the full rectangular page.
                let angle = 118.0 * Double.pi / 180
                let dx = CGFloat(sin(angle)), dy = CGFloat(-cos(angle))
                let length = abs(size.width * dx) + abs(size.height * dy)
                let halfX = dx * length / max(1, size.width) / 2
                let halfY = dy * length / max(1, size.height) / 2
                LinearGradient(stops: [
                    .init(color: .clear, location: scheme == .dark ? 0.18 : 0.20),
                    .init(color: YubaiColor.windowLight.opacity(scheme == .dark ? 18.0 / 255 : 199.0 / 255), location: scheme == .dark ? 0.34 : 0.36),
                    .init(color: .clear, location: scheme == .dark ? 0.52 : 0.54)
                ], startPoint: UnitPoint(x: 0.5 - halfX, y: 0.5 - halfY), endPoint: UnitPoint(x: 0.5 + halfX, y: 0.5 + halfY))
                let radius = max(1, size.width * 1.3)
                RadialGradient(stops: [
                    .init(color: YubaiColor.windowLight.opacity(scheme == .dark ? 20.0 / 255 : 1), location: 0),
                    .init(color: .clear, location: 0.62)
                ], center: .topLeading, startRadius: 0, endRadius: radius)
                    .frame(width: radius, height: radius)
                    .scaleEffect(x: 1, y: size.height * 0.55 / radius, anchor: .topLeading)
                    .frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
                if showsBamboo {
                    BambooShadow(trigger: bambooTrigger)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
        }
    }
    public init(showsBamboo: Bool = false, bambooTrigger: Int = 0) {
        self.showsBamboo = showsBamboo
        self.bambooTrigger = bambooTrigger
    }
}

private struct PaperBackground: ViewModifier {
    @Environment(\.yubaiRootSurface) private var rootSurface
    @Environment(\.yubaiSheetSurface) private var inSheet
    func body(content: Content) -> some View {
        if rootSurface || inSheet { content }
        else { content.background { PaperCanvas() } }
    }
}

extension View {
    public func paperBackground() -> some View { modifier(PaperBackground()) }
}
