import SwiftUI
import YubaiDesignSystem

/// All confirmation sheets use the same content-sized surface and amber action.
struct ConfirmationSheet<Actions: View>: View {
    @State private var measuredHeight: CGFloat = 300
    let title: String
    var consequence: String? = nil
    @ViewBuilder let actions: Actions
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: YubaiSpace.gapGroup) {
                Text(title).yubaiFont(YubaiFont.navTitle).fixedSize(horizontal: false, vertical: true)
                if let consequence { Text(consequence).yubaiFont(YubaiFont.body).foregroundStyle(YubaiColor.labelSecondary) }
                actions
            }.fixedSize(horizontal: false, vertical: true).padding(YubaiSpace.insetPage).padding(.top, YubaiSpace.sheetHeaderTop)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if $0 > 0 { measuredHeight = $0 } }
        }.scrollBounceBehavior(.basedOnSize).modifier(ScrollContentViewport())
            .yubaiSheetBackground().presentationDetents([.height(measuredHeight), .large]).presentationDragIndicator(.visible)
    }
}
