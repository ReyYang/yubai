import SwiftUI
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

extension View {
    /// The root draws the amber bar itself, above its own overlays; a system sheet's host draws it inside the sheet.
    /// `lockScreen`: the lock's window (`SecurityShield`), which takes every failure while the ledger is locked, since
    /// the pages and sheets kept under the lock cannot be seen.
    func appErrors(drawsBar: Bool = true, lockScreen: Bool = false) -> some View {
        modifier(AppErrorPresenter(drawsBar: drawsBar, lockScreen: lockScreen))
    }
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
        case .backupPassword:
            store.navigation.settingsSheet = nil; store.navigation.sheet = nil
            store.navigation.tabRouteRequest = .backup
        }
    }
}

private struct AppErrorPresenter: ViewModifier {
    let drawsBar: Bool
    let lockScreen: Bool
    @Environment(AppStore.self) private var store
    @State private var identity = UUID()
    /// Routes failures and shows their dialog: the lock screen while locked, else the topmost host under it.
    private var routes: Bool {
        lockScreen ? store.ledger.locked : !store.ledger.locked && store.navigation.errorHosts.last == identity
    }
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if drawsBar, routes, let bar = store.navigation.warning {
                    WarningBarView(bar: bar)
                }
            }
            .onAppear { if !lockScreen, !store.navigation.errorHosts.contains(identity) { store.navigation.errorHosts.append(identity) } }
            .onDisappear { store.navigation.errorHosts.removeAll { $0 == identity } }
            // Only the topmost host routes: a failure that needs no dialog becomes the amber bar.
            .onChange(of: store.navigation.error, initial: true) { _, message in
                guard let message, routes,
                      !WarningBar.needsDialog(message, ledgerUnreadable: store.ledger.loadFailure != nil) else { return }
                store.navigation.error = nil
                store.navigation.warning = WarningBar(message: WarningBar.reason(message))
            }
            .alert("需要留意", isPresented: Binding(get: { store.navigation.error.map { WarningBar.needsDialog($0, ledgerUnreadable: store.ledger.loadFailure != nil) } == true && routes }, set: { value in if !value && routes { store.navigation.error = nil } })) {
                #if os(iOS)
                if let message = store.navigation.error, ["权限", "授权", "通知没开"].contains(where: message.contains) {
                    Button("去设置") {
                        let address = message.contains("通知") ? UIApplication.openNotificationSettingsURLString : UIApplication.openSettingsURLString
                        if let settings = URL(string: address) { UIApplication.shared.open(settings) }; store.navigation.error = nil
                    }
                }
                #endif
                Button("知道了", role: .cancel) { store.navigation.error = nil }
            } message: { Text(store.navigation.error ?? "") }
    }
}
