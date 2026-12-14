import SwiftUI
import YubaiDesignSystem

/// All confirmation sheets use the same content-sized drawer surface and amber action.
struct ConfirmationSheet<Actions: View>: View {
    let title: String
    var consequence: String? = nil
    @ViewBuilder let actions: Actions
    var body: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.gapGroup) {
            Text(title).yubaiFont(YubaiFont.navTitle).fixedSize(horizontal: false, vertical: true)
            if let consequence { Text(consequence).yubaiFont(YubaiFont.body).foregroundStyle(YubaiColor.labelSecondary) }
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(YubaiSpace.insetPage)
        .padding(.top, YubaiSpace.space8)
    }
}
