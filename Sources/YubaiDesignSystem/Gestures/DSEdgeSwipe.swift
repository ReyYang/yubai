import SwiftUI
#if os(iOS)
import UIKit
#endif

#if os(iOS)
/// A hidden navigation bar drops the default gesture's eligibility check.
private struct DSEdgeSwipe: UIViewControllerRepresentable {
    var enabled = true
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) { uiViewController.enabled = enabled }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        private weak var edgeSwipe: UIGestureRecognizer?
        private weak var originalDelegate: (any UIGestureRecognizerDelegate)?
        private var wasEnabled = false
        /// Off while the page holds something that must not be swiped away (a confirm sheet mid-restore).
        var enabled = true

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let edge = navigationController?.interactivePopGestureRecognizer, edge.delegate !== self else { return }
            edgeSwipe = edge
            originalDelegate = edge.delegate
            wasEnabled = edge.isEnabled
            edge.delegate = self
            edge.isEnabled = true
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            guard let edgeSwipe, edgeSwipe.delegate === self else { return }
            edgeSwipe.delegate = originalDelegate
            edgeSwipe.isEnabled = wasEnabled
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let navigationController else { return false }
            return navigationController.viewControllers.count > 1 && navigationController.transitionCoordinator == nil
        }
    }
}
#endif

extension View {
    @ViewBuilder public func dsEdgeSwipeBack(enabled: Bool = true) -> some View {
        #if os(iOS)
        background(DSEdgeSwipe(enabled: enabled).allowsHitTesting(false))
        #else
        self
        #endif
    }
}
