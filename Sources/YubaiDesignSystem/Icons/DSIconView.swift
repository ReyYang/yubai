import SwiftUI
import YubaiCore

public struct DSIconView: View {
    public let icon: DS.Icon
    public let size: CGFloat
    public var color: Color? = nil

    /// Remix filled outlines, plus the stroked line of custom glyphs, parsed once on the 24 grid.
    private static let cachedPaths: [DS.Icon: (fill: Path, stroke: Path?)] = {
        var map: [DS.Icon: (fill: Path, stroke: Path?)] = [:]
        map.reserveCapacity(DS.Icon.allCases.count)
        for glyph in DS.Icon.allCases {
            map[glyph] = (buildPath(from: glyph.pathData), glyph.stroke.map { buildPath(from: $0.pathData) })
        }
        return map
    }()

    static func buildPath(from d: String) -> Path {
        var path = Path()
        guard let commands = try? SVGPathParser.parse(d) else { return path }
        for command in commands {
            switch command {
            case .moveTo(let point):
                path.move(to: CGPoint(x: point.x, y: point.y))
            case .lineTo(let point):
                path.addLine(to: CGPoint(x: point.x, y: point.y))
            case .cubicTo(let c1, let c2, let end):
                path.addCurve(
                    to: CGPoint(x: end.x, y: end.y),
                    control1: CGPoint(x: c1.x, y: c1.y),
                    control2: CGPoint(x: c2.x, y: c2.y)
                )
            case .quadTo(let control, let end):
                path.addQuadCurve(
                    to: CGPoint(x: end.x, y: end.y),
                    control: CGPoint(x: control.x, y: control.y)
                )
            case .close:
                path.closeSubpath()
            }
        }
        return path
    }

    public var body: some View {
        let scale = size / DS.Icon.grid
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        let paths = Self.cachedPaths[icon] ?? (Path(), nil)
        let fillStyle: AnyShapeStyle = color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.foreground)
        Rectangle()
            .fill(fillStyle)
            .frame(width: size, height: size)
            .mask {
                ZStack {
                    paths.fill.applying(transform).fill(Color.black)
                    if let stroke = paths.stroke, let width = icon.stroke?.width {
                        stroke.applying(transform).stroke(Color.black, style: StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            .accessibilityHidden(true)
    }
    nonisolated public init(icon: DS.Icon, size: CGFloat, color: Color? = nil) {
        self.icon = icon
        self.size = size
        self.color = color
    }
}

extension DS.Icon {
    public func view(size: CGFloat, color: Color? = nil) -> DSIconView {
        DSIconView(icon: self, size: size, color: color)
    }
}

extension Label where Title == Text, Icon == DSIconView {
    public init(_ title: LocalizedStringKey, icon: DS.Icon, size: CGFloat, color: Color? = nil) {
        self.init { Text(title) } icon: { DSIconView(icon: icon, size: size, color: color) }
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, icon: DS.Icon, size: CGFloat, color: Color? = nil) {
        self.init { Text(title) } icon: { DSIconView(icon: icon, size: size, color: color) }
    }
}
