import SwiftUI
import YubaiDesignSystem

struct LocalSourcePill: View {
    @Environment(\.surfacePresentations) private var presentations
    @State private var sourceFrame = CGRect.zero
    var body: some View {
        Button {
            presentations.presentPopover(from: sourceFrame) {
                VStack(spacing: YubaiSpace.gapGroup) {
                    LabeledContent("读取", value: "本机")
                    LabeledContent("云端发送", value: "0 行")
                }.yubaiFont(YubaiFont.callout).padding(YubaiSpace.insetPage).presentationCompactAdaptation(.popover)
            }
        } label: { Pill(text: "本机", variant: .neutral, showsDot: false) }
            .buttonStyle(PressButtonStyle()).frame(minHeight: YubaiSize.tapMin)
            .accessibilityLabel("在本机读取，没有发给云端").accessibilityHint("查看来源详情")
            .deferredGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { sourceFrame = $0 }
    }
}
