import SwiftUI

/// Insertion and removal shapes that go with a role. When motion is reduced they only fade.
extension DSMotion {
    /// A row inserted into or removed from a card list (animated by `.layout`).
    static func rowTransition(reduceMotion: Bool) -> AnyTransition {
        (reduceMotion ? AnyTransition.opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            .passingTouchesWhenLeaving.animation(animation(.layout, reduceMotion: reduceMotion, property: .opacity))
    }

    /// A toast rises in with `.popIn` and fades out with `.dismiss`.
    static func toastTransition(reduceMotion: Bool) -> AnyTransition {
        let insertion: AnyTransition = reduceMotion ? .opacity : .offset(y: YubaiSpace.gapGroup).combined(with: .opacity)
        return .asymmetric(insertion: insertion.animation(animation(.popIn, reduceMotion: reduceMotion, property: .opacity)),
                           removal: AnyTransition.opacity.passingTouchesWhenLeaving.animation(animation(.dismiss, reduceMotion: reduceMotion, property: .opacity)))
    }
}

/// A view on its way out stops taking touches the moment its removal starts: the fade still plays,
/// but the next tap reaches what is underneath instead of a scrim, catcher or bar that is already gone.
public struct DSPassTouchesWhenLeaving: Transition {
    public init() {}
    public func body(content: Content, phase: TransitionPhase) -> some View {
        content.allowsHitTesting(phase != .didDisappear)
    }
}

public extension AnyTransition {
    /// This transition, letting touches through for as long as the removal plays.
    var passingTouchesWhenLeaving: AnyTransition { combined(with: AnyTransition(DSPassTouchesWhenLeaving())) }
}
