import SwiftUI

private struct ChipSelection: ViewModifier {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    let selected: Bool
    func body(content: Content) -> some View {
        content.animation(YubaiMotion.control(reduceMotion: reduceMotion), value: selected)
    }
}

extension View {
    func chipSelection(_ selected: Bool) -> some View { modifier(ChipSelection(selected: selected)) }
}
