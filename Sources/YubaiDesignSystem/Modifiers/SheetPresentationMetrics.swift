import SwiftUI
#if os(iOS)
import UIKit
#endif

/// iOS 26 keeps a partial-height sheet inset at rest. UIKit scales its hosting
/// view (424/440 in run 3), so 44 layout points become 42.4 screen points even
/// after the presentation finishes. Measure that transform instead of guessing
/// a device inset or enlarging targets only for tests.
public struct SheetPresentationMetrics: ViewModifier {
    @State private var scale: CGFloat = 1
    public init() {}
    public func body(content: Content) -> some View {
        content.environment(\.yubaiPresentationScale, scale)
            #if os(iOS)
            .background { PresentationScaleReader(scale: $scale).frame(width: 0, height: 0).allowsHitTesting(false) }
            #endif
    }
}

#if os(iOS)
private struct PresentationScaleReader: UIViewRepresentable {
    @Binding var scale: CGFloat
    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) { view.changed = { scale = $0 } }
    final class Anchor: UIView {
        var changed: ((CGFloat) -> Void)?
        private var last: CGFloat = 1
        private var link: CADisplayLink?
        private final class Tick: NSObject {
            weak var anchor: Anchor?
            init(_ anchor: Anchor) { self.anchor = anchor }
            @objc func read() { anchor?.readScale() }
        }
        init() { super.init(frame: .zero); isUserInteractionEnabled = false; accessibilityElementsHidden = true }
        required init?(coder: NSCoder) { fatalError() }
        deinit { link?.invalidate() }
        override func didMoveToWindow() {
            super.didMoveToWindow(); link?.invalidate(); link = nil
            if window != nil {
                let link = CADisplayLink(target: Tick(self), selector: #selector(Tick.read))
                link.add(to: .main, forMode: .common); self.link = link
                readScale()
            }
        }
        private func readScale() {
            guard let window else { return }
            let unit = convert(CGRect(x: 0, y: 0, width: 100, height: 100), to: window)
            let scale = min(1, min(unit.width, unit.height) / 100)
            // Ignore entrance/exit zoom; measure targets after it settles.
            // Keep tracking detent changes for the sheet's lifetime.
            guard scale > 0.8, abs(scale - last) > 0.0001 else { return }
            last = scale
            DispatchQueue.main.async { [weak self] in self?.changed?(scale) }
        }
    }
}
#endif
