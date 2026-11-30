import SwiftUI

private struct MessageEntrance: ViewModifier {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    @State private var visible = false
    let user: Bool
    func body(content: Content) -> some View {
        content.opacity(user || visible ? 1 : 0).offset(y: user || reduceMotion || visible ? 0 : YubaiSpace.space8)
            .onAppear {
                guard !user else { return }
                withAnimation(YubaiMotion.entrance(reduceMotion: reduceMotion)) { visible = true }
            }
    }
}

extension View {
    func messageEntrance(user: Bool) -> some View { modifier(MessageEntrance(user: user)) }
}
