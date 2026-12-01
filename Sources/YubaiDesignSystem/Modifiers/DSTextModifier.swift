import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

private struct DSTextModifier: ViewModifier {
    let style: DS.TextStyle
    /// Largest Dynamic Type growth for this text, as a multiple of the token size; nil follows the system.
    var maxScale: CGFloat? = nil
    #if os(iOS)
    @ScaledMetric private var scaledSize: CGFloat
    #else
    private let scaledSize: CGFloat
    #endif

    init(_ style: DS.TextStyle, maxScale: CGFloat? = nil) {
        self.style = style
        self.maxScale = maxScale
        #if os(iOS)
        _scaledSize = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
        #else
        scaledSize = style.size
        #endif
    }

    func body(content: Content) -> some View {
        let scaledSize = maxScale.map { min(self.scaledSize, style.size * $0) } ?? self.scaledSize
        let scale = scaledSize / style.size
        let font = Font.system(size: scaledSize, weight: style.weight, design: style.design)
        // Native font line height already contains leading. Add only the missing
        // part of the token's line box, including around a single line.
        #if os(iOS)
        let weight: UIFont.Weight = style.weight == .semibold ? .semibold : (style.weight == .medium ? .medium : .regular)
        let nativeLineHeight = UIFont.systemFont(ofSize: scaledSize, weight: weight).lineHeight
        #else
        let weight: NSFont.Weight = style.weight == .semibold ? .semibold : (style.weight == .medium ? .medium : .regular)
        let native = NSFont.systemFont(ofSize: scaledSize, weight: weight)
        let nativeLineHeight = native.ascender - native.descender + native.leading
        #endif
        let lineBox = style.lineHeight * scale
        let extraLeading = max(0, lineBox - nativeLineHeight)
        content.font(style.monospacedDigit ? font.monospacedDigit() : font)
            .tracking(style.tracking * scale)
            .lineSpacing(extraLeading)
            .padding(.vertical, extraLeading / 2)
            .frame(minHeight: lineBox)
    }
}

extension View {
    public func dsText(_ style: DS.TextStyle) -> some View { modifier(DSTextModifier(style)) }
    /// The token style, growing with Dynamic Type only up to `maxScale` × its size (the hero number).
    public func dsText(_ style: DS.TextStyle, maxScale: CGFloat) -> some View { modifier(DSTextModifier(style, maxScale: maxScale)) }
}
