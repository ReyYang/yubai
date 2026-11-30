import SwiftUI
#if os(iOS)
import UIKit
#endif

extension View {
    func numericInput() -> some View {
        #if os(iOS)
        self.keyboardType(.decimalPad).background { NumberKeyboardAccessory().frame(width: 0, height: 0) }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// A native input accessory avoids competing with the form's FocusState or duplicating keyboard toolbar items.
struct NumberKeyboardAccessory: UIViewRepresentable {
    public func makeUIView(context: Context) -> Anchor { Anchor(frame: .zero) }
    public func updateUIView(_ view: Anchor, context: Context) { DispatchQueue.main.async { view.install() } }
    public final class Anchor: UIView {
        public override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; accessibilityElementsHidden = true }
        public required init?(coder: NSCoder) { fatalError() }
        public override func didMoveToWindow() { super.didMoveToWindow(); DispatchQueue.main.async { self.install() } }
        public func install() {
            func fields(_ view: UIView) -> [UITextField] {
                if let field = view as? UITextField { return [field] }
                return view.subviews.flatMap(fields)
            }
            var host = superview
            for _ in 0..<8 {
                guard let container = host else { return }
                let numeric = fields(container).filter { [.decimalPad, .numberPad, .asciiCapableNumberPad].contains($0.keyboardType) }
                if !numeric.isEmpty {
                    for field in numeric where field.inputAccessoryView?.accessibilityIdentifier != "numberKeyboardDone" {
                        let toolbar = UIToolbar(); toolbar.autoresizingMask = [.flexibleWidth]; toolbar.accessibilityIdentifier = "numberKeyboardDone"; toolbar.sizeToFit()
                        let done = UIBarButtonItem(title: "完成", style: .done, target: Target.shared, action: #selector(Target.finish))
                        done.setTitleTextAttributes([.foregroundColor: UIColor(YubaiColor.brandInk), .font: UIFontMetrics.default.scaledFont(for: .systemFont(ofSize: 16, weight: .medium))], for: .normal)
                        toolbar.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), done]
                        field.inputAccessoryView = toolbar
                        if field.isFirstResponder { field.reloadInputViews() }
                    }
                    return
                }
                host = container.superview
            }
        }
    }
    @MainActor final class Target: NSObject {
        public static let shared = Target()
        @objc public func finish() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
    }
}
#endif
