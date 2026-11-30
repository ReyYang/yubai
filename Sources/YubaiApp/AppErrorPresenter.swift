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
            .onAppear { if !store.errorHosts.contains(identity) { store.errorHosts.append(identity) } }
            .onDisappear { store.errorHosts.removeAll { $0 == identity } }
            .alert("需要留意", isPresented: Binding(get: { store.error != nil && store.errorHosts.last == identity }, set: { value in if !value && store.errorHosts.last == identity { store.error = nil } })) {
                #if os(iOS)
                if (store.error ?? "").contains("权限") || (store.error ?? "").contains("授权") {
                    Button("去设置") { if let settings = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(settings) }; store.error = nil }
                }
                #endif
                if store.loadFailure != nil { Button("恢复账本") { store.error = nil; store.sheet = .history } }
                Button("知道了", role: .cancel) { store.error = nil }
            } message: { Text(store.error ?? "") }
    }
}
