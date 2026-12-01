import SwiftUI
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

extension View {
    /// The root draws the amber bar itself, above its own overlays; a system sheet's host draws it inside the sheet.
    func appErrors(drawsBar: Bool = true) -> some View { modifier(AppErrorPresenter(drawsBar: drawsBar)) }
}

/// The amber bar for one failure: the reason, and a way to fix it when there is one place to go.
struct WarningBarView: View {
    let bar: WarningBar
    @Environment(AppStore.self) private var store

    var body: some View {
        Toast(text: bar.message, undoTitle: bar.action?.title ?? "", onUndo: bar.action.map { action in { run(action) } },
              onDismiss: { if store.navigation.warning?.id == bar.id { store.navigation.warning = nil } },
              messageIdentifier: "warningMessage", undoIdentifier: "warningAction", tone: .warning)
            .id(bar.id)
    }

    private func run(_ action: WarningBar.Action) {
        store.navigation.warning = nil
        switch action {
        case .storage:
            store.navigation.settingsSheet = nil; store.navigation.sheet = nil
            store.navigation.tabRouteRequest = .storage
        }
    }
}

private struct AppErrorPresenter: ViewModifier {
    let drawsBar: Bool
    @Environment(AppStore.self) private var store
    @State private var identity = UUID()
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if drawsBar, store.navigation.errorHosts.last == identity, let bar = store.navigation.warning {
                    WarningBarView(bar: bar)
                }
            }
            .onAppear { if !store.navigation.errorHosts.contains(identity) { store.navigation.errorHosts.append(identity) } }
            .onDisappear { store.navigation.errorHosts.removeAll { $0 == identity } }
            // Only the topmost host routes: a failure that needs no dialog becomes the amber bar.
            .onChange(of: store.navigation.error, initial: true) { _, message in
                guard let message, store.navigation.errorHosts.last == identity,
                      !WarningBar.needsDialog(message, ledgerUnreadable: store.ledger.loadFailure != nil) else { return }
                store.navigation.error = nil
                store.navigation.warning = WarningBar(message: WarningBar.reason(message))
            }
            .alert("需要留意", isPresented: Binding(get: { store.navigation.error.map { WarningBar.needsDialog($0, ledgerUnreadable: store.ledger.loadFailure != nil) } == true && store.navigation.errorHosts.last == identity }, set: { value in if !value && store.navigation.errorHosts.last == identity { store.navigation.error = nil } })) {
                #if os(iOS)
                if let message = store.navigation.error, ["权限", "授权", "通知没开"].contains(where: message.contains) {
                    Button("去设置") {
                        let address = message.contains("通知") ? UIApplication.openNotificationSettingsURLString : UIApplication.openSettingsURLString
                        if let settings = URL(string: address) { UIApplication.shared.open(settings) }; store.navigation.error = nil
                    }
                }
                #endif
                if store.ledger.loadFailure != nil { Button("恢复账本") { store.navigation.error = nil; store.navigation.sheet = .history } }
                Button("知道了", role: .cancel) { store.navigation.error = nil }
            } message: { Text(store.navigation.error ?? "") }
    }
}
