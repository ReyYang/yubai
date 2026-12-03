import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The toast floats over the viewport. Extra scroll content lets the last row
/// move wholly above it without moving the header or shrinking the page.
private struct ToastContentSlot: ViewModifier {
    @Environment(\.yubaiToastClearance) private var clearance
    @Environment(\.yubaiSheetSurface) private var inSheet
    func body(content: Content) -> some View {
        content.contentMargins(.bottom, !inSheet && clearance > 0 ? clearance + YubaiSpace.gapGroup : nil, for: .scrollContent)
    }
}

#if os(iOS)
/// Style the native back item so its title, pop gesture and navigation history stay native.
private struct NavigationBackPaper: UIViewControllerRepresentable {
    let escape: NavigationEscape
    @Environment(\.colorScheme) private var scheme
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        escape.controller = controller
        controller.dark = scheme == .dark
        controller.applySurface()
    }
    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var dark = false
        /// DS `back` at 22 pt, drawn like DSIconView: Remix filled outline on the 24 grid.
        static func backGlyph(color: UIColor) -> UIImage {
            let size = HomeSpec.navIcon, scale = size / DS.Icon.grid
            let path = DSIconView.buildPath(from: DS.Icon.back.pathData)
            let bezier = UIBezierPath(cgPath: path.applying(CGAffineTransform(scaleX: scale, y: scale)).cgPath)
            return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
                color.setFill(); bezier.fill()
            }.withRenderingMode(.alwaysOriginal)
        }
        override func loadView() {
            view = UIView(); view.backgroundColor = .clear
            view.isUserInteractionEnabled = false; view.accessibilityElementsHidden = true
        }
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); applySurface() }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); applySurface() }
        func applySurface() {
            guard let bar = navigationController?.navigationBar else { return }
            bar.layer.sublayers?.filter { $0.name == "yubai.headerFade" }.forEach { $0.removeFromSuperlayer() }
            guard let previous = bar.items?.dropLast().last else { return }
            let fade = CAGradientLayer()
            fade.name = "yubai.headerFade"
            fade.frame = CGRect(x: 0, y: bar.bounds.height, width: bar.bounds.width, height: 24)
            fade.colors = [UIColor(YubaiColor.canvas).cgColor, UIColor(YubaiColor.canvas).withAlphaComponent(0).cgColor]
            bar.layer.addSublayer(fade)
            bar.clipsToBounds = false
            previous.backButtonDisplayMode = .minimal
            let back = previous.backBarButtonItem ?? UIBarButtonItem(title: "", style: .plain, target: nil, action: nil)
            back.title = ""
            back.accessibilityLabel = "返回"
            // UIKit exposes the native item as BackButton on iOS 26.
            // All UI tests use this same native identifier.
            back.accessibilityIdentifier = "BackButton"
            // The DS back glyph alone: no circle, no shadow, no shared glass background.
            // Native item keeps edge-swipe back, root awareness and the BackButton identifier.
            if #available(iOS 26, *) { back.hidesSharedBackground = true }
            let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
            let glyph = Self.backGlyph(color: UIColor(DS.Color.ink).resolvedColor(with: traits))
            if let bar = navigationController?.navigationBar {
                let appearance = UINavigationBarAppearance()
                appearance.setBackIndicatorImage(glyph, transitionMaskImage: glyph)
                appearance.configureWithOpaqueBackground()
                appearance.backgroundColor = UIColor(YubaiColor.canvas)
                appearance.shadowColor = .clear
                appearance.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 16, weight: .bold)), .foregroundColor: UIColor(YubaiColor.label)]
                bar.standardAppearance = appearance; bar.scrollEdgeAppearance = appearance; bar.compactAppearance = appearance
            }
            previous.backBarButtonItem = back
            // iOS 26 wraps the system back item in a glass circle even with hidesSharedBackground,
            // so pushed old pages carry their own plain DS back item instead.
            if let current = bar.topItem, current !== previous {
                let button = UIButton(type: .system)
                button.setImage(glyph, for: .normal)
                button.frame = CGRect(x: 0, y: 0, width: DS.Size.tapMin, height: DS.Size.tapMin)
                button.contentHorizontalAlignment = .leading
                button.accessibilityLabel = "返回"
                button.accessibilityIdentifier = "BackButton"
                button.addAction(UIAction { [weak self] _ in self?.navigationController?.popViewController(animated: true) }, for: .primaryActionTriggered)
                let item = UIBarButtonItem(customView: button)
                if #available(iOS 26, *) { item.hidesSharedBackground = true }
                current.hidesBackButton = true
                current.leftBarButtonItem = item
                // A custom leading item turns off edge-swipe back; keep it for every pushed page.
                navigationController?.interactivePopGestureRecognizer?.delegate = self
                navigationController?.interactivePopGestureRecognizer?.isEnabled = true
            }
        }

        /// VoiceOver's escape on a pushed page: the same pop as the DS back item. False only on a stack's root, so a
        /// pushed page keeps escape even mid push or pop: it then does nothing, rather than letting the sheet close.
        func popIfPushed() -> Bool {
            guard let navigationController, navigationController.viewControllers.count > 1 else { return false }
            if navigationController.transitionCoordinator == nil { navigationController.popViewController(animated: true) }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let navigationController else { return false }
            return navigationController.viewControllers.count > 1 && navigationController.transitionCoordinator == nil
        }
    }
}

@MainActor private final class NavigationEscape {
    weak var controller: NavigationBackPaper.Controller?
}

/// The DS back item and VoiceOver's escape. With the system back button hidden UIKit no longer pops on escape, so
/// a pushed page pops itself; a stack's root passes escape to its sheet (unsaved changes still ask) or ignores it.
private struct NavigationBack: ViewModifier {
    @State private var escape = NavigationEscape()
    @Environment(\.yubaiSheetEscape) private var sheetEscape
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .background { NavigationBackPaper(escape: escape).frame(width: YubaiSpace.none, height: YubaiSpace.none) }
            .accessibilityAction(.escape) {
                if escape.controller?.popIfPushed() == true { return }
                if let sheetEscape, !sheetEscape.escape() { dismiss() }
            }
    }
}
#endif

extension View {
    public func yubaiNavigation() -> some View {
        self.modifier(ToastContentSlot()).paperBackground().tint(YubaiColor.brandInk)
            .environment(\.yubaiRootSurface, false).environment(\.yubaiFormSurface, false)
            #if os(iOS)
            .modifier(NavigationBack())
            // SwiftUI owns the navigation item and rewrites hidesBackButton whenever it updates it (a save, a toast);
            // declared here, it stays hidden and only NavigationBackPaper's DS back item shows on pushed pages.
            .navigationBarBackButtonHidden(true)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(YubaiColor.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            #endif
    }
}
