import SwiftUI

/// CoreGraphics-only artwork. Every path/context is owned by its caller.
enum BambooSilhouette {
    /// Exact contours of Assets.xcassets/BambooShadow.imageset/BambooShadow.svg.
    /// Keep its viewBox clipping, aspect fit and SVG's downward y direction.
    /// Drawing paths avoids lazy platform asset rasterization shared by named
    /// images, the other appearance and SwiftUI's separate brand artwork.
    static func draw(in bitmap: CGContext, size: CGSize, alignment: CGSize) {
        let viewBox = CGRect(x: 430, y: 250, width: 480, height: 640)
        let fit = min(alignment.width / viewBox.width, alignment.height / viewBox.height)
        bitmap.saveGState()
        defer { bitmap.restoreGState() }
        bitmap.translateBy(x: (size.width - viewBox.width * fit) / 2, y: (size.height + viewBox.height * fit) / 2)
        bitmap.scaleBy(x: fit, y: -fit)
        bitmap.translateBy(x: -viewBox.minX, y: -viewBox.minY)
        bitmap.clip(to: viewBox)
        let contours: [[CGFloat]] = [
            [407, 864, 462, 796, 524, 702, 586, 602, 628, 534, 670, 468, 710, 404,
             676, 472, 636, 540, 596, 608, 534, 708, 472, 802, 418, 872],
            [624, 554, 602, 454, 612, 362, 648, 284, 668, 366, 668, 460, 634, 558],
            [594, 592, 552, 510, 514, 438, 476, 376, 534, 430, 578, 502, 606, 586],
            [582, 608, 530, 552, 492, 496, 466, 438, 522, 480, 564, 538, 594, 600],
            [626, 552, 704, 500, 788, 462, 872, 438, 804, 494, 722, 538, 634, 566],
            [606, 580, 680, 554, 756, 544, 828, 544, 758, 574, 684, 590, 614, 594],
            [580, 616, 646, 610, 708, 634, 758, 680, 692, 660, 632, 644, 576, 630]
        ]
        for contour in contours {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: contour[0], y: contour[1]))
            for i in stride(from: 2, to: contour.count, by: 6) {
                path.addCurve(to: CGPoint(x: contour[i + 4], y: contour[i + 5]),
                              control1: CGPoint(x: contour[i], y: contour[i + 1]),
                              control2: CGPoint(x: contour[i + 2], y: contour[i + 3]))
            }
            path.closeSubpath()
            bitmap.addPath(path); bitmap.fillPath()
        }
        bitmap.translateBy(x: 506, y: 735)
        bitmap.rotate(by: -53 * .pi / 180)
        bitmap.fillEllipse(in: CGRect(x: -8.5, y: -5, width: 17, height: 10))
    }
}

struct BambooShadow: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    public let trigger: Int
    private let cache = BambooRasterCache.shared
    @ViewBuilder private var branch: some View {
        if let image = cache.image(scheme: scheme, scale: displayScale) {
            image.resizable().frame(width: YubaiSize.bambooShadow.width + BambooRasterCache.padding * 2,
                                    height: YubaiSize.bambooShadow.height + BambooRasterCache.padding * 2)
                .padding(-BambooRasterCache.padding)
        }
    }
    public var body: some View {
        Group {
            if reduceMotion { branch }
            else {
                branch.keyframeAnimator(initialValue: CGFloat.zero, trigger: trigger) { content, angle in
                    content.rotationEffect(.degrees(Double(max(-3, min(3, angle)))), anchor: UnitPoint(x: -0.04, y: 0.96))
                } keyframes: { _ in
                    SpringKeyframe(CGFloat(2.5), duration: YubaiMotion.durationSwayHalf, spring: YubaiMotion.livelySpring)
                    SpringKeyframe(CGFloat.zero, duration: YubaiMotion.durationSwayHalf, spring: YubaiMotion.livelySpring)
                }
            }
        }.rotationEffect(.degrees(-12)).scaleEffect(x: 1, y: -1)
            .opacity(scheme == .dark ? 0.12 : 0.11)
            .offset(x: 74, y: -58).allowsHitTesting(false).accessibilityHidden(true)
    }
}
