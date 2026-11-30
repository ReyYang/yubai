import SwiftUI
#if os(iOS)
import UIKit
#endif

#if os(iOS)
/// SwiftUI only sees the card-sized container. The decorative overflow stays in
/// UIKit, outside both SwiftUI layout and the enclosing element's AX bounds.
@MainActor struct PaperShadowView: UIViewRepresentable {
    @Environment(\.displayScale) private var displayScale
    public let shape: RoundedRectangle
    public let scheme: ColorScheme
    let increasedContrast: Bool
    let onRasterFailure: @MainActor () -> Void

    public func makeUIView(context: Context) -> ShadowView { ShadowView(frame: .zero) }
    public func updateUIView(_ view: ShadowView, context: Context) {
        view.shape = shape
        view.scheme = scheme
        view.scale = displayScale
        view.increasedContrast = increasedContrast
        view.onRasterFailure = onRasterFailure
        view.setNeedsLayout()
    }
    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: ShadowView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    final class ShadowView: UIView {
        public var shape = RoundedRectangle(cornerRadius: 0, style: .continuous)
        public var scheme: ColorScheme = .light
        public var scale: CGFloat = 1
        var increasedContrast = false
        var onRasterFailure: (@MainActor () -> Void)?
        private let imageView = UIImageView()
        private var padding: CGFloat = 0
        private struct RenderKey: Equatable {
            let size: CGSize; let cornerSize: CGSize; let style: String
            let dark: Bool; let scale: CGFloat; let increasedContrast: Bool
        }
        private var lastRender: RenderKey?

        public override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            clipsToBounds = false
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            accessibilityElementsHidden = true
            imageView.contentMode = .scaleToFill
            imageView.isUserInteractionEnabled = false
            imageView.isAccessibilityElement = false
            imageView.accessibilityElementsHidden = true
            addSubview(imageView)
        }
        public required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        public override func layoutSubviews() {
            super.layoutSubviews()
            // A zero-sized layout is not a rendering failure (e.g. before mount).
            guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else {
                imageView.image = nil
                lastRender = nil
                return
            }
            let key = RenderKey(size: bounds.size, cornerSize: shape.cornerSize, style: String(describing: shape.style),
                                dark: scheme == .dark, scale: scale, increasedContrast: increasedContrast)
            if key != lastRender {
                lastRender = key
                if let raster = PaperShadowCache.image(shape: shape, size: bounds.size, scheme: scheme, scale: scale, increasedContrast: increasedContrast) {
                    padding = raster.padding
                    let caps = UIEdgeInsets(top: raster.caps.top, left: raster.caps.leading,
                                            bottom: raster.caps.bottom, right: raster.caps.trailing)
                    imageView.image = raster.image.resizableImage(withCapInsets: caps, resizingMode: .stretch)
                } else {
                    imageView.image = nil
                    // Defer SwiftUI state changes until UIKit finishes layout.
                    // A failed renderer uses the original live double shadow.
                    Task { @MainActor [weak self] in
                        guard let self, self.lastRender == key, self.imageView.image == nil else { return }
                        self.onRasterFailure?()
                    }
                }
            }
            imageView.frame = bounds.insetBy(dx: -padding, dy: -padding)
        }
    }
}
#endif

#if os(iOS)
@MainActor private enum PaperShadowCache {
    struct Raster { let image: UIImage; let caps: EdgeInsets; let padding: CGFloat }
    private struct Key: Hashable {
        let radiusX: CGFloat; let radiusY: CGFloat; let style: String
        let dark: Bool; let scale: CGFloat; let width: CGFloat; let height: CGFloat; let increasedContrast: Bool
    }
    private static var images: [Key: Raster] = [:]
    static func image(shape: RoundedRectangle, size: CGSize, scheme: ColorScheme, scale: CGFloat, increasedContrast: Bool) -> Raster? {
        guard size.width > 0, size.height > 0, scale > 0 else { return nil }
        let near = YubaiShadow.cardNear, far = YubaiShadow.card
        // Keep four blur radii on each side of a corner; only the constant middle
        // strips stretch. Short cards retain their full dimension so opposite
        // edges' blur kernels continue to overlap exactly as on the live shape.
        let spread = ceil(4 * (near.radius + far.radius))
        let padding = spread + ceil(max(abs(near.x) + abs(far.x), abs(near.y) + abs(far.y)))
        let edgeX = shape.cornerSize.width + spread, edgeY = shape.cornerSize.height + spread
        let width = min(size.width, edgeX * 2 + 1 / scale)
        let height = min(size.height, edgeY * 2 + 1 / scale)
        let key = Key(radiusX: shape.cornerSize.width, radiusY: shape.cornerSize.height,
                      style: String(describing: shape.style), dark: scheme == .dark, scale: scale, width: width, height: height, increasedContrast: increasedContrast)
        if let cached = images[key] { return cached }
        let extent = CGSize(width: width + padding * 2, height: height + padding * 2)
        // Draw the cached nine-slice directly into a CPU bitmap. ImageRenderer
        // + Canvas produced a lazy RenderBox image whose later draw blocked
        // UIKit layout waiting for a GPU image phase in the run-4 logs.
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        let nearColor = UIColor(near.color).resolvedColor(with: traits).cgColor
        let farColor = UIColor(far.color).resolvedColor(with: traits).cgColor
        let path = shape.path(in: CGRect(x: padding, y: padding, width: width, height: height)).cgPath
        let format = UIGraphicsImageRendererFormat(); format.scale = scale; format.opaque = false
        format.preferredRange = .standard
        let bitmap = UIGraphicsImageRenderer(size: extent, format: format).image { renderer in
            let context = renderer.cgContext
            // Near shadow, then the far shadow of that complete layer, using
            // the same DS tokens. The opaque card covers the source silhouette.
            context.setShadow(offset: CGSize(width: far.x, height: far.y), blur: far.radius, color: farColor)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setShadow(offset: CGSize(width: near.x, height: near.y), blur: near.radius, color: nearColor)
            context.addPath(path); context.setFillColor(UIColor.black.cgColor); context.fillPath()
            context.endTransparencyLayer()
        }
        let caps = EdgeInsets(top: padding + (height - 1 / scale) / 2, leading: padding + (width - 1 / scale) / 2,
                             bottom: padding + (height - 1 / scale) / 2, trailing: padding + (width - 1 / scale) / 2)
        let raster = Raster(image: bitmap, caps: caps, padding: padding)
        if images.count >= 64 { images.removeAll(keepingCapacity: true) }
        images[key] = raster; return raster
    }
}
#endif
