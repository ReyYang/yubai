import SwiftUI

public struct AssistantMark: View {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    public var size: CGFloat = 26
    public var color = YubaiColor.brandGlyph
    public var thinking = false
    private var leaf: some View {
        ZStack {
            BambooLeaf().fill(color)
            Path { path in
                path.move(to: CGPoint(x: size * 3.2 / 24, y: size * 15.5 / 24))
                path.addLine(to: CGPoint(x: size * 1.6 / 24, y: size * 17.2 / 24))
            }.stroke(color, style: StrokeStyle(lineWidth: size * 1.6 / 24, lineCap: .round))
        }
    }
    public var body: some View {
        Group {
            if thinking && !reduceMotion {
                leaf.phaseAnimator([false, true]) { content, right in
                    content.rotationEffect(.degrees(right ? 6 : -6), anchor: UnitPoint(x: 3.2 / 24, y: 15.5 / 24))
                } animation: { _ in DSMotion.Loop.breathe.animation }
            } else { leaf.transaction { $0.animation = nil; $0.disablesAnimations = true } }
        }.frame(width: size, height: size)
            .transaction { if !thinking || reduceMotion { $0.animation = nil; $0.disablesAnimations = true } }
            .accessibilityElement(children: .ignore).accessibilityAddTraits(.isImage)
            .accessibilityLabel(thinking ? "余白正在思考" : "余白")
    }
    public init(size: CGFloat = 26, color: Color = YubaiColor.brandGlyph, thinking: Bool = false) {
        self.size = size
        self.color = color
        self.thinking = thinking
    }
}

private struct BambooLeaf: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: .zero)
        path.addCurve(to: CGPoint(x: 6.6, y: -3.9), control1: CGPoint(x: 1.2, y: -1.4), control2: CGPoint(x: 2.7, y: -3.7))
        path.addCurve(to: CGPoint(x: 19.5, y: 2), control1: CGPoint(x: 11.7, y: -2.7), control2: CGPoint(x: 16.8, y: 0.2))
        path.addCurve(to: CGPoint(x: 6.2, y: 3), control1: CGPoint(x: 16.4, y: 2.3), control2: CGPoint(x: 11.3, y: 3.9))
        path.addCurve(to: .zero, control1: CGPoint(x: 2.7, y: 2.9), control2: CGPoint(x: 1, y: 1.2))
        path.closeSubpath()
        let scale = min(rect.width, rect.height) / 24
        return path.applying(CGAffineTransform(rotationAngle: -38 * .pi / 180))
            .applying(CGAffineTransform(translationX: 3.2, y: 15.5))
            .applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: rect.midX - 12 * scale, ty: rect.midY - 12 * scale))
    }
}
