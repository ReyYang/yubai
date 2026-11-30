import SwiftUI

/// Insertion and removal shapes that go with a role. When motion is reduced they only fade.
extension DSMotion {
    /// A row inserted into or removed from a card list (animated by `.layout`).
    static func rowTransition(reduceMotion: Bool) -> AnyTransition {
        (reduceMotion ? AnyTransition.opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            .animation(animation(.layout, reduceMotion: reduceMotion, property: .opacity))
    }

    /// A toast rises in with `.popIn` and fades out with `.dismiss`.
    static func toastTransition(reduceMotion: Bool) -> AnyTransition {
        let insertion: AnyTransition = reduceMotion ? .opacity : .offset(y: YubaiSpace.gapGroup).combined(with: .opacity)
        return .asymmetric(insertion: insertion.animation(animation(.popIn, reduceMotion: reduceMotion, property: .opacity)),
                           removal: .opacity.animation(animation(.dismiss, reduceMotion: reduceMotion, property: .opacity)))
    }
}
