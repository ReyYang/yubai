import SwiftUI

/// Canvas numbers the shared components draw with. The app adds its page-only
/// numbers in an extension in `Sources/YubaiApp/Features/Settings/SettingsSpec.swift`.
public enum SettingsSpec {
    static let knobInset: CGFloat = 2 // canvas Settings.dc.html: switch knob inset
    public static let disabledOpacity = 0.4 // SPEC §5: chips while cloud AI is off
    static let toneHeight: CGFloat = 30 // canvas Settings.dc.html: 温和 / 直接 segmented control
    static let toneInset: CGFloat = 2 // canvas Settings.dc.html: compact segmented inset
    static let searchHeight: CGFloat = 40 // design-v2 canvas Main.dc.html: 商户记到哪个分类 search
}
