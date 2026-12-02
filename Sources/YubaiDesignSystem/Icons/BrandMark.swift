import SwiftUI

/// Monochrome paper and cloth; the small tag is separated with its host surface color.
public struct BrandMark: View {
    @Environment(\.dsReduceMotion) private var reduceMotion
    public var size: CGFloat = 43
    public var background = YubaiColor.canvas
    var jumpTrigger = 0
    private var tag: some View {
        RoundedRectangle(cornerRadius: size / 24, style: .continuous)
            .fill(.foreground)
            .overlay { RoundedRectangle(cornerRadius: size / 24, style: .continuous).stroke(background, lineWidth: size / 24) }
            .frame(width: size * 4.2 / 24, height: size * 3 / 24)
    }
    public var body: some View {
        ZStack(alignment: .topLeading) {
            let outline = RoundedRectangle(cornerRadius: size * 5.2 / 24, style: .continuous)
            outline.fill(.foreground)
                .mask(alignment: .trailing) { Rectangle().frame(width: size * 6 / 24) }
                .frame(width: size * 18 / 24, height: size * 18 / 24).offset(x: size * 3 / 24, y: size * 3 / 24)
            outline.stroke(.foreground, lineWidth: size * (size >= 40 ? 1.6 : 1.8) / 24)
                .frame(width: size * 18 / 24, height: size * 18 / 24).offset(x: size * 3 / 24, y: size * 3 / 24)
            Group {
                if reduceMotion { tag }
                else {
                    tag.keyframeAnimator(initialValue: CGFloat.zero, trigger: jumpTrigger) { content, y in
                        content.offset(y: y)
                    } keyframes: { _ in
                        SpringKeyframe(CGFloat(-1.5), duration: YubaiMotion.durationTagHopHalf, spring: DSMotion.snappy)
                        SpringKeyframe(CGFloat.zero, duration: YubaiMotion.durationTagHopHalf, spring: DSMotion.snappy)
                    }
                }
            }.offset(x: size * 13.4 / 24, y: size * 6.4 / 24)
        }
        // Top-leading: the offsets above place each part on the 24 grid from the corner, as the SVG does.
        .frame(width: size, height: size, alignment: .topLeading).accessibilityElement(children: .ignore).accessibilityLabel("余白")
    }
    public init(size: CGFloat = 43, background: Color = YubaiColor.canvas, jumpTrigger: Int = 0) {
        self.size = size
        self.background = background
        self.jumpTrigger = jumpTrigger
    }
}

struct PaperClothOutline: Shape {
    public func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: CGRect(x: 3, y: 3, width: 18, height: 18), cornerSize: CGSize(width: 5.2, height: 5.2))
        path.move(to: CGPoint(x: 15, y: 3)); path.addLine(to: CGPoint(x: 15, y: 6.4))
        path.move(to: CGPoint(x: 15, y: 9.4)); path.addLine(to: CGPoint(x: 15, y: 21))
        path.addRoundedRect(in: CGRect(x: 13.4, y: 6.4, width: 4.2, height: 3), cornerSize: CGSize(width: 1, height: 1))
        let scale = min(rect.width, rect.height) / 24
        return path.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: rect.midX - 12 * scale, ty: rect.midY - 12 * scale))
    }
}

struct NowTabGlyph: View {
    public var size: CGFloat
    public var selected: Bool
    public var body: some View {
        PaperClothOutline().stroke(.foreground, style: StrokeStyle(lineWidth: size * (selected ? 1.9 : 1.6) / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}
