import SwiftUI
#if os(iOS)
import UIKit
#endif

public struct LegacySheetDismissal: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsDrawerDismiss) private var drawerDismiss
    #if os(iOS)
    @State private var dismissal = LegacySheetDismissalContext()
    #endif

    public init() {}
    public func body(content: Content) -> some View {
        content
            #if os(iOS)
            .background { LegacySheetScrimTap(context: dismissal, dismiss: { if let drawerDismiss { drawerDismiss() } else { dismiss() } }).allowsHitTesting(false) }
            #endif
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("nativeSheetSurface")
            #if os(iOS)
            // A page in the sheet answers VoiceOver's escape first (yubaiNavigation); its root hands it back here.
            .environment(\.yubaiSheetEscape, dismissal)
            #endif
            .accessibilityAction(.escape) {
                #if os(iOS)
                if dismissal.escape() { return }
                #endif
                if let drawerDismiss { drawerDismiss() } else { dismiss() }
            }
    }
}

#if os(iOS)
/// The sheet's escape: ask the presentation as a pull-down does (unsaved changes keep it), else dismiss.
@MainActor final class LegacySheetDismissalContext {
    fileprivate weak var controller: LegacySheetScrimTap.Controller?

    /// False while the sheet has not found its presentation yet; the caller then dismisses directly.
    func escape() -> Bool { controller?.requestDismissal() ?? false }
}

extension EnvironmentValues {
    @Entry var yubaiSheetEscape: LegacySheetDismissalContext? = nil
}
#endif

#if os(iOS)
/// UIKit owns the detent, grabber and dimming view. Detect only touches outside
/// the presented surface, and use the same dismissal delegate as a downward pan.
private struct LegacySheetScrimTap: UIViewControllerRepresentable {
    let context: LegacySheetDismissalContext
    let dismiss: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        self.context.controller = controller
        controller.dismiss = dismiss
    }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.detach() }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var dismiss: () -> Void = {}
        private weak var presentation: UIPresentationController?
        private weak var host: UIViewController?
        private lazy var tap: UITapGestureRecognizer = {
            let gesture = UITapGestureRecognizer(target: self, action: #selector(scrimTapped))
            gesture.name = "Yubai.LegacySheetScrim"
            gesture.delegate = self
            return gesture
        }()

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            var candidate = parent
            while let controller = candidate {
                if controller.presentingViewController != nil, let presentation = controller.presentationController {
                    self.presentation = presentation
                    host = controller
                    if let container = presentation.containerView,
                       container.gestureRecognizers?.contains(where: { $0.name == tap.name }) != true {
                        container.addGestureRecognizer(tap)
                    }
                    return
                }
                candidate = controller.parent
            }
        }

        func detach() { tap.view?.removeGestureRecognizer(tap) }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let host, host.presentedViewController == nil,
                  let presentation, let container = presentation.containerView,
                  let surface = presentation.presentedView else { return false }
            return !surface.bounds.contains(touch.location(in: surface))
                && container.bounds.contains(touch.location(in: container))
        }

        @objc private func scrimTapped() { _ = requestDismissal() }

        func requestDismissal() -> Bool {
            guard let presentation, let host, host.presentedViewController == nil else { return false }
            if presentation.delegate?.presentationControllerShouldDismiss?(presentation) == false || host.isModalInPresentation {
                presentation.delegate?.presentationControllerDidAttemptToDismiss?(presentation)
            } else {
                dismiss()
            }
            return true
        }
    }
}
#endif
