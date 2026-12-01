import SwiftUI
#if os(iOS)
import UIKit
#endif

public struct SystemSettingsButton: View {
    public enum Pane { case speech, notifications }
    @Environment(\.openURL) private var openURL
    public let title: String
    public let pane: Pane
    public var body: some View {
        Button(title) {
            #if os(iOS)
            let address = pane == .notifications ? UIApplication.openNotificationSettingsURLString : UIApplication.openSettingsURLString
            if let url = URL(string: address) { openURL(url) }
            #endif
        }.frame(minHeight: YubaiSize.tapMin).accessibilityHint("打开系统设置，调整余白的权限")
    }
    public init(title: String, pane: Pane) {
        self.title = title
        self.pane = pane
    }
}
