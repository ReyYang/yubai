import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

public enum YubaiColor {
    public static let white = Color.white // legacy: no DS v4 token
    public static let canvas = DS.Color.bg
    public static let card = DS.Color.surface
    public static let raised = DS.Color.raised
    static let keypadTray = DS.Color.tray
    public static let key = DS.Color.key
    public static let keyFn = DS.Color.keyFn
    static let keyPressed = adaptive(0xf1e9d5, 0x353026) // legacy: no DS v4 token
    static let keyFnPressed = adaptive(0xccc0a4, 0x4a4436) // legacy: no DS v4 token
    // Solid bottom edge: radius 0, x 0, y 1; removed at touch-down.
    static let shadowKey = adaptive(0x4a4030, 0x000000, lightAlpha: 0x38 / 255.0, darkAlpha: 0x73 / 255.0) // legacy: no DS v4 token

    public static let paperSheet = adaptive(0xfefbea, 0x2a251c) // legacy: no DS v4 token
    // A slightly lighter sheet, blended entirely from the existing paper/light palette.
    static func receiptPaper(for scheme: ColorScheme) -> Color {
        if scheme == .dark { return raised }
        if #available(macOS 15, *) { return paperSheet.mix(with: windowLight, by: 0.65) }
        return raised
    }
    public static let paperInset = adaptive(0xede6d3, 0x353026) // legacy: no DS v4 token
    static let glassBar = adaptive(0xfefbea, 0x353026, lightAlpha: 204.0 / 255, darkAlpha: 217.0 / 255) // legacy: no DS v4 token
    static let windowLight = adaptive(0xfffdf3, 0xe9cf9f) // legacy: no DS v4 token
    static let bambooShadowLightRGB: UInt32 = 0x2f4a2e // legacy: no DS v4 token
    static let bambooShadowDarkRGB: UInt32 = 0x86a884 // legacy: no DS v4 token
    static let bambooShadow = adaptive(bambooShadowLightRGB, bambooShadowDarkRGB) // legacy: no DS v4 token
    public static let selected = DS.Color.selected
    public static let label = DS.Color.ink
    public static let labelMuted = DS.Color.ink2
    public static let labelSecondary = DS.Color.ink3
    public static let separator = DS.Color.separator
    public static let grabber = DS.Color.grabber
    static let borderDashed = adaptive(0xcfc3ae, 0x5a5040) // legacy: no DS v4 token
    public static let brand = DS.Color.accent
    public static let onBrand = DS.Color.onAccent
    public static let brandInk = DS.Color.accentInk
    public static let brandTint = DS.Color.accentSoft
    public static let brandTintStrong = adaptive(0x2f4a2e, 0xdcebd0) // legacy: no DS v4 token
    static let brandMark = adaptive(0x6e926e, 0x86a884) // legacy: no DS v4 token
    public static let brandGlyph = adaptive(0x3f6a3e, 0xa9c9a6) // legacy: no DS v4 token
    public static let amberTint = DS.Color.warnSoft
    public static let amberInk = DS.Color.warnInk
    public static let amberStrong = adaptive(0x5e3f17, 0xf3ddb3) // legacy: no DS v4 token
    public static let amberDot = DS.Color.warn
    static let amberMark = adaptive(0xd9b77e, 0xc9a061) // legacy: no DS v4 token
    public static let seriesSoft = DS.Color.chart3
    public static let series2 = adaptive(0x8fae88, 0x4e6a4c) // legacy: no DS v4 token
    public static let series3 = adaptive(0xc3d3b8, 0x3e523c) // legacy: no DS v4 token
    public static let neutralStrong = DS.Color.chart4
    public static let neutralSoft = DS.Color.track
    public static let outflow = adaptive(0xb09e80, 0x8c7b5f) // legacy: no DS v4 token
    static let chartRule = DS.Color.chevron
    static let chartGuide = adaptive(0x8c806b, 0x8c806b) // legacy: no DS v4 token
    public static let toggleOn = DS.Color.accent
    public static let iconTile = adaptive(0xede6d3, 0xede6d3) // legacy: no DS v4 token
    public static let iconInk = adaptive(0x3e3224, 0x3e3224) // legacy: no DS v4 token
    /// Native swipe-action fill for delete: white UIKit labels stay ≥ 4.8:1 in both appearances.
    static let swipeDelete = adaptive(0x9e3f2c, 0xb85440) // legacy: no DS v4 token

    public static func adaptive(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: isDark ? darkAlpha : lightAlpha)
        }))
        #elseif os(iOS)
        return Color(uiColor: UIColor(dynamicProvider: { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: isDark ? darkAlpha : lightAlpha)
        }))
        #endif
    }
}
