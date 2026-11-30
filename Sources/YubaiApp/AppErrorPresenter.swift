import SwiftUI
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

extension View {
    func appErrors() -> some View { modifier(AppErrorPresenter()) }
}

private struct AppErrorPresenter: ViewModifier {
    @Environment(AppStore.self) private var store
    @State private var identity = UUID()
    func body(content: Content) -> some View {
        content
            .onAppear { if !store.navigation.errorHosts.contains(identity) { store.navigation.errorHosts.append(identity) } }
            .onDisappear { store.navigation.errorHosts.removeAll { $0 == identity } }
            .alert("需要留意", isPresented: Binding(get: { store.navigation.error != nil && store.navigation.errorHosts.last == identity }, set: { value in if !value && store.navigation.errorHosts.last == identity { store.navigation.error = nil } })) {
                #if os(iOS)
                if (store.navigation.error ?? "").contains("权限") || (store.navigation.error ?? "").contains("授权") {
                    Button("去设置") { if let settings = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(settings) }; store.navigation.error = nil }
                }
                #endif
                if store.ledger.loadFailure != nil { Button("恢复账本") { store.navigation.error = nil; store.navigation.sheet = .history } }
                Button("知道了", role: .cancel) { store.navigation.error = nil }
            } message: { Text(store.navigation.error ?? "") }
    }
}
