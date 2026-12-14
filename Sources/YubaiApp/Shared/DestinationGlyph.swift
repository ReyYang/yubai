import SwiftUI
import YubaiDesignSystem

/// 三个标签页的图标：底栏和 macOS 侧栏共用。
struct DestinationGlyph: View {
    let destination: Destination
    var selected = false
    var size: CGFloat = YubaiSize.tabIcon
    var body: some View {
        glyph.frame(width: size, height: size).accessibilityHidden(true)
    }
    @ViewBuilder private var glyph: some View {
        switch destination {
        case .insights: DSIconView(icon: .tabOverview, size: size)
        case .ledger: DSIconView(icon: .tabHome, size: size)
        case .yubai: AssistantMark(size: size, color: selected ? YubaiColor.brandGlyph : YubaiColor.labelSecondary)
        }
    }
}
