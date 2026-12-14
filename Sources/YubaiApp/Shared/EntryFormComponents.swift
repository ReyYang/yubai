import SwiftUI
import YubaiCore
import YubaiDesignSystem

private struct RootTabScroll: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduceMotion
    let tab: Destination
    #if os(iOS)
    @State private var position = ScrollPosition(edge: .top)
    #endif
    @ViewBuilder func body(content: Content) -> some View {
        #if os(iOS)
        content.scrollPosition($position).onChange(of: store.navigation.rootScrollRequest[tab]) { _, _ in
            withAnimation(DSMotion.animation(.scroll, reduceMotion: reduceMotion)) { position.scrollTo(edge: .top) }
        }
        #else
        content
        #endif
    }
}
extension View {
    @ViewBuilder func rootTabScroll(_ tab: Destination?) -> some View {
        if let tab { modifier(RootTabScroll(tab: tab)) }
        else { self }
    }
}

// MARK: - Round 45 entry components
