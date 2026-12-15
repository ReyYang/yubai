import SwiftUI

/// The page a draft route opens (`ActiveDraftGuard`), on a tab's stack or on the stack inside 导入.
/// `close` takes the draft out of the registry, which pops the page.
struct DraftPageView: View {
    let route: DraftRoute
    let close: () -> Void
    @Environment(AppStore.self) private var store

    var body: some View {
        switch route.page {
        case .fixedFlow(let opening): FixedFlowEditor(store: store, draft: route.id, opening: opening, close: close)
        case .receipt(let photo): ReceiptCaptureFlow(store: store, draft: route.id, imageData: photo, close: close)
        }
    }
}
