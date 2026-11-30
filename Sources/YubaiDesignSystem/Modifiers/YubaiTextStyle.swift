import SwiftUI

private struct YubaiTextStyle: ViewModifier {
    let style: YubaiFont.Style
    var weight: Font.Weight?
    @ScaledMetric private var size: CGFloat
    init(_ style: YubaiFont.Style, weight: Font.Weight?) {
        self.style = style; self.weight = weight
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }
    func body(content: Content) -> some View {
        let scale = size / style.size
        let font = Font.system(size: size, weight: weight ?? style.weight, design: style.design)
        content.font(style.family == .num ? font.monospacedDigit() : font)
            .lineSpacing((style.lineHeight - style.size) * scale)
            .tracking(style.tracking * scale)
    }
}

/// A single line still needs the token's full line box (lineSpacing only
/// affects additional lines). Sheet scaling must not shave off its glyphs.
private struct TextLineBox: ViewModifier {
    @ScaledMetric private var height: CGFloat
    init(_ style: YubaiFont.Style) {
        _height = ScaledMetric(wrappedValue: style.lineHeight, relativeTo: style.relativeTo)
    }
    func body(content: Content) -> some View { content.frame(minHeight: height) }
}

/// Draw outlines in their final layout frame, proportional to adjacent text.
private struct TextIconSize: ViewModifier {
    @ScaledMetric private var side: CGFloat
    init(_ size: CGFloat, relativeTo style: YubaiFont.Style) {
        _side = ScaledMetric(wrappedValue: size, relativeTo: style.relativeTo)
    }
    func body(content: Content) -> some View {
        content.frame(width: side, height: side)
    }
}

extension View {
    public func yubaiFont(_ style: YubaiFont.Style, weight: Font.Weight? = nil) -> some View { modifier(YubaiTextStyle(style, weight: weight)) }
    func yubaiTextLineBox(_ style: YubaiFont.Style) -> some View { modifier(TextLineBox(style)) }
    func yubaiTextIcon(_ size: CGFloat, relativeTo style: YubaiFont.Style) -> some View { modifier(TextIconSize(size, relativeTo: style)) }
}
