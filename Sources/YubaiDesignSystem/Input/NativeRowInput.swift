import SwiftUI
import YubaiCore
#if os(iOS)
import UIKit
#endif

#if os(iOS)
/// A coordinator can remain on several controllers after completion. Keep its
/// terminal observation for as long as that exact object is alive; registering
/// again can wait for a completion that UIKit has already delivered.
@MainActor public final class NativePresentationTransitions {
    public static let shared = NativePresentationTransitions()
    private final class Observation {
        weak var coordinator: AnyObject?
        var completed = false
        var callbacks: [(Bool) -> Void] = []
        init(_ coordinator: AnyObject) { self.coordinator = coordinator }
    }
    private var observations: [ObjectIdentifier: Observation] = [:]

    public func isActive(_ coordinator: UIViewControllerTransitionCoordinator, completion: ((Bool) -> Void)? = nil) -> Bool {
        observations = observations.filter { $0.value.coordinator != nil }
        let object = coordinator as AnyObject, key = ObjectIdentifier(object)
        if let observation = observations[key], observation.coordinator === object {
            if !observation.completed, let completion { observation.callbacks.append(completion) }
            return !observation.completed
        }
        let observation = Observation(object)
        observations[key] = observation
        if let completion { observation.callbacks.append(completion) }
        let registered = coordinator.animate(alongsideTransition: nil) { [observation] context in
            observation.completed = true
            let callbacks = observation.callbacks
            observation.callbacks = []
            callbacks.forEach { $0(context.isCancelled) }
        }
        if !registered { observation.completed = true; observation.callbacks = [] }
        return !observation.completed
    }
}
#endif

#if os(iOS)
@MainActor public protocol NativeInputAppearance: AnyObject {
    var hasAppeared: Bool { get }
    #if DEBUG && targetEnvironment(simulator)
    var focusHostIdentifier: String { get }
    #endif
}
#endif

#if os(iOS)
struct NativeRowInput: UIViewControllerRepresentable {
    @Binding public var text: String
    public let placeholder: String
    public let label: String
    public let identifier: String
    public let multiline: Bool
    public let numeric: Bool
    public let secure: Bool
    let maximumLines: Int
    let verticalInset: CGFloat
    let fontSize: CGFloat
    public let minimum: CGFloat
    public let enabled: Bool
    public let focus: FocusState<Bool>.Binding
    let preservesTextFocus: Bool
    public let editingChanged: (Bool) -> Void
    public let search: Bool
    public let autofocus: Bool
    public var submit: (() -> Void)?
    public func makeCoordinator() -> Coordinator { Coordinator(self) }
    public func makeUIViewController(context: Context) -> Controller {
        let controller = Controller(multiline: multiline)
        let host = controller.host
        host.field.delegate = context.coordinator
        host.editor.delegate = context.coordinator
        host.field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return controller
    }
    public func updateUIViewController(_ controller: Controller, context: Context) {
        let host = controller.host
        context.coordinator.parent = self
        let coordinator = context.coordinator
        host.focusChanged = { [weak coordinator] in coordinator?.parent.focus.wrappedValue = $0 }
        host.editingChanged = { [weak coordinator] in coordinator?.parent.editingChanged($0) }
        let font = UIFont.systemFont(ofSize: fontSize)
        host.minimum = minimum; host.maximumLines = maximumLines
        if host.field.font != font { host.field.font = font }
        if host.editor.font != font { host.editor.font = font }
        if host.placeholder.font != font { host.placeholder.font = font }
        let inset = max(verticalInset, (minimum - font.lineHeight) / 2)
        let textInsets = UIEdgeInsets(top: inset, left: 0, bottom: inset, right: 0)
        if host.editor.textContainerInset != textInsets { host.editor.textContainerInset = textInsets }
        host.placeholder.text = placeholder; host.field.placeholder = placeholder
        if host.field.isSecureTextEntry != secure { host.field.isSecureTextEntry = secure }
        host.field.keyboardType = numeric ? .decimalPad : .default
        host.field.returnKeyType = search ? .search : .done
        host.field.autocorrectionType = secure ? .no : .default
        host.field.autocapitalizationType = secure ? .none : .sentences
        host.editor.returnKeyType = submit == nil ? .default : .done
        host.field.textColor = UIColor(YubaiColor.label); host.editor.textColor = UIColor(YubaiColor.label)
        host.placeholder.textColor = UIColor(YubaiColor.labelSecondary).withAlphaComponent(0.5)
        host.field.tintColor = UIColor(YubaiColor.brandInk); host.editor.tintColor = UIColor(YubaiColor.brandInk)
        if host.field.markedTextRange == nil, host.field.text != text { host.field.text = text }
        if host.editor.markedTextRange == nil, host.editor.text != text { host.editor.text = text }
        host.placeholder.isHidden = !text.isEmpty
        host.field.isEnabled = enabled; host.editor.isEditable = enabled
        let input: UIView = multiline ? host.editor : host.field
        input.accessibilityIdentifier = identifier; input.accessibilityLabel = label
        host.configureAutofocus(autofocus, enabled: enabled, acknowledged: focus.wrappedValue && input.isFirstResponder)
        // UIKit owns the active session, including an autofocus form presented
        // from a pushed evidence page. A live Dynamic Type/detent relayout can
        // reset SwiftUI's focus scope while the same native editor is editing.
        // Do not translate that write-back into resignFirstResponder. Return,
        // interactive keyboard dismissal, another responder and teardown still
        // end the session through UIKit. This previously protected keypad rows
        // only, leaving correction forms vulnerable to this focus-scope reset.
        if preservesTextFocus && enabled && host.desiredFocus && input.isFirstResponder {
            if !focus.wrappedValue {
                host.traceFocus("preserve native session across false binding")
                DispatchQueue.main.async { [weak host] in
                    guard let host, host.desiredFocus, input.isFirstResponder else { return }
                    host.focusChanged?(true)
                }
            }
        } else { host.desiredFocus = enabled && (host.reconcileFocus(focus.wrappedValue) || host.pendingAutofocus) }
        if host.desiredFocus != input.isFirstResponder { host.scheduleFocusUpdate() }
    }
    public static func dismantleUIViewController(_ controller: Controller, coordinator: Coordinator) {
        let host = controller.host
        host.dismantle()
        host.field.delegate = nil; host.editor.delegate = nil
    }
    public func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: Controller, context: Context) -> CGSize? {
        let width = proposal.width ?? YubaiSize.fieldMinimum
        return CGSize(width: width, height: uiViewController.host.height(for: width))
    }
    public final class Controller: UIViewController {
        public let host: FieldHost
        public init(multiline: Bool) { host = FieldHost(multiline: multiline); super.init(nibName: nil, bundle: nil) }
        public required init?(coder: NSCoder) { fatalError() }
        public override func loadView() { view = host }
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated); host.hasAppeared = false; host.traceFocus("viewWillAppear")
        }
        public override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            host.hasAppeared = true; host.scheduleFocusUpdate()
            host.traceFocus("viewDidAppear")
        }
        override func viewWillDisappear(_ animated: Bool) {
            host.hasAppeared = false; host.traceFocus("viewWillDisappear"); super.viewWillDisappear(animated)
        }
    }
    final class FieldHost: UIView, NativeInputAppearance {
        public let field = UITextField()
        public let editor = UITextView()
        public let placeholder = UILabel()
        public let multiline: Bool
        var desiredFocus = false {
            didSet { if oldValue != desiredFocus { focusRevision &+= 1 } }
        }
        var focusChanged: ((Bool) -> Void)?
        public var editingChanged: ((Bool) -> Void)?
        public var hasAppeared = false
        #if DEBUG && targetEnvironment(simulator)
        private let focusTraceID = UUID().uuidString
        public var focusHostIdentifier: String { focusTraceID }
        #endif
        func traceFocus(_ event: String) {
            #if DEBUG && targetEnvironment(simulator)
            guard DSUITestHooks.isScripted else { return }
            let input: UIView = multiline ? editor : field
            DSUITestHooks.recordInputFocus?("\(input.accessibilityIdentifier ?? "input") host=\(focusTraceID) \(event) " +
                "appeared=\(hasAppeared) desired=\(desiredFocus) responder=\(input.isFirstResponder) attached=\(window != nil) bounds=\(bounds)", window)
            #endif
        }
        private var awaitingPresentation = false
        private var dismantled = false
        private var focusRevision = 0
        private var focusUpdateScheduled = false
        private var requestedAutofocus = false
        private(set) var pendingAutofocus = false
        private var pendingFocusPublication: Bool?
        public var minimum = YubaiSize.tapMin
        var maximumLines = 6
        public init(multiline: Bool) {
            self.multiline = multiline
            super.init(frame: .zero)
            backgroundColor = .clear
            clipsToBounds = true
            isAccessibilityElement = false
            field.borderStyle = .none
            editor.backgroundColor = .clear
            editor.textContainerInset = .zero
            editor.textContainer.lineFragmentPadding = 0
            // Never toggle this from layoutSubviews. Changing scrolling changes
            // UITextView's intrinsic measurement and can alternate indefinitely
            // with SwiftUI Form row sizing when the keyboard appears.
            editor.isScrollEnabled = true
            placeholder.isAccessibilityElement = false; placeholder.isUserInteractionEnabled = false
            if multiline { addSubview(editor); addSubview(placeholder) } else { addSubview(field) }
            // The native editor fills the entire host, including its padding.
            // Let its own tap/selection recognizers acquire first responder.
            // Publishing focus from an additional parent tap recognizer starts
            // a SwiftUI focus/detent update before UIKit finishes that gesture.
            setContentHuggingPriority(.defaultLow, for: .horizontal)
            setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        public required init?(coder: NSCoder) { fatalError() }
        func configureAutofocus(_ autofocus: Bool, enabled: Bool, acknowledged: Bool) {
            // A Form can attach this host before laying it out. Keep the initial
            // request until UIKit starts editing and SwiftUI acknowledges it;
            // an initial false focus binding is not a cancellation of autofocus.
            if autofocus && enabled && !requestedAutofocus {
                requestedAutofocus = true; pendingAutofocus = true
            }
            if !autofocus || acknowledged { pendingAutofocus = false }
        }
        func reconcileFocus(_ bound: Bool) -> Bool {
            // updateUIView can see the old binding before a deferred delegate
            // publication arrives. Do not turn that stale value into a new
            // request revision that drops the publication (or reopens a keyboard
            // whose native end-editing callback just closed it).
            if pendingFocusPublication == bound { pendingFocusPublication = nil }
            return pendingFocusPublication ?? bound
        }
        public func height(for width: CGFloat) -> CGFloat {
            guard multiline else { return max(minimum, ceil(field.font?.lineHeight ?? minimum)) }
            // Measuring the live editor mutates its text container/contentSize.
            // Use an independent string measurement with the same font/insets.
            let font = editor.font ?? .systemFont(ofSize: YubaiFont.fieldValue.size)
            var text = editor.text ?? ""
            if text.isEmpty || text.hasSuffix("\n") { text += " " }
            let measured = (text as NSString).boundingRect(
                with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil).height
            return TextInputMetrics.height(textHeight: measured, lineHeight: font.lineHeight,
                verticalInset: editor.textContainerInset.top, minimum: minimum, maximumLines: maximumLines)
        }
        public override func layoutSubviews() {
            super.layoutSubviews()
            if field.frame != bounds { field.frame = bounds }
            if editor.frame != bounds { editor.frame = bounds }
            let line = editor.font?.lineHeight ?? minimum
            placeholder.frame = CGRect(x: 0, y: max(0, (bounds.height - line) / 2), width: bounds.width, height: line)
            // The editor and its AX frame are both the full row height.
            // Layout never acquires focus or writes SwiftUI state. A host that
            // was empty at attachment needs a new asynchronous readiness event.
            let input: UIView = multiline ? editor : field
            if desiredFocus && !input.isFirstResponder && !bounds.isEmpty && !awaitingPresentation { scheduleFocusUpdate() }
        }
        public override func didMoveToWindow() { super.didMoveToWindow(); traceFocus("didMoveToWindow"); scheduleFocusUpdate() }
        func scheduleFocusUpdate() {
            guard !focusUpdateScheduled else { return }
            focusUpdateScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                focusUpdateScheduled = false; updateFocus()
            }
        }
        private func waitForPresentation(in attachedWindow: UIWindow) -> Bool {
            var responder: UIResponder? = self
            while let next = responder?.next {
                if let controller = next as? UIViewController, let transition = controller.transitionCoordinator {
                    awaitingPresentation = true
                    let active = NativePresentationTransitions.shared.isActive(transition) { [weak self, weak attachedWindow] cancelled in
                        guard let self, !dismantled else { return }
                        awaitingPresentation = false
                        if cancelled {
                            pendingAutofocus = false; desiredFocus = false; publishFocus(false)
                            return
                        }
                        // Finish UIKit's completion transaction before asking
                        // for a responder. All completed ancestors stay known.
                        guard let attachedWindow, window === attachedWindow else { return }
                        scheduleFocusUpdate()
                    }
                    if active { return true }
                    awaitingPresentation = false
                }
                responder = next
            }
            return false
        }
        func updateFocus() {
            guard !dismantled else { return }
            let input: UIView = multiline ? editor : field
            // Ending editing must never acquire focus again, including during
            // dismissal. A pending transition is only an initial focus request.
            if !desiredFocus {
                if input.isFirstResponder { traceFocus("resign requested"); input.resignFirstResponder() }
                return
            }
            // Attachment/layout can precede the hosted sheet's presentation
            // (and even creation of its coordinator). Only UIKit appearance
            // completion grants the initial focus request.
            guard hasAppeared, let attachedWindow = window, !bounds.isEmpty,
                  !input.isFirstResponder, !awaitingPresentation else { return }
            if waitForPresentation(in: attachedWindow) { return }
            traceFocus("become requested")
            input.becomeFirstResponder()
        }
        func editingEnded() {
            guard !dismantled else { return }
            traceFocus("native editing ended")
            pendingAutofocus = false; desiredFocus = false; publishFocus(false)
        }
        func editingBegan() {
            guard !dismantled else { return }
            traceFocus("native editing began")
            desiredFocus = true; publishFocus(true)
        }
        private func publishFocus(_ value: Bool) {
            pendingFocusPublication = value
            let revision = focusRevision
            DispatchQueue.main.async { [weak self] in
                guard let self, !dismantled, focusRevision == revision, desiredFocus == value else { return }
                focusChanged?(value)
                editingChanged?(value)
            }
        }
        func dismantle() {
            traceFocus("dismantle")
            dismantled = true; hasAppeared = false; pendingAutofocus = false; pendingFocusPublication = nil; desiredFocus = false
            focusChanged = nil; editingChanged = nil
            // Resign even if a presentation callback is pending. The callback
            // cannot revive this editor after SwiftUI has removed its sheet.
            let input: UIView = multiline ? editor : field
            if input.isFirstResponder { input.resignFirstResponder() }
        }
    }
    public final class Coordinator: NSObject, UITextFieldDelegate, UITextViewDelegate {
        public var parent: NativeRowInput
        public init(_ parent: NativeRowInput) { self.parent = parent }
        @objc public func changed(_ field: UITextField) {
            let text = field.text ?? ""
            if parent.text != text { parent.text = text }
        }
        func textFieldDidBeginEditing(_ textField: UITextField) {
            (textField.superview as? FieldHost)?.editingBegan()
        }
        func textFieldDidEndEditing(_ textField: UITextField) { (textField.superview as? FieldHost)?.editingEnded() }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            (textField.superview as? FieldHost)?.desiredFocus = false
            parent.submit?(); parent.focus.wrappedValue = false; textField.resignFirstResponder(); return true
        }
        func textViewDidChange(_ textView: UITextView) {
            let text = textView.text ?? ""
            if parent.text != text { parent.text = text }
            (textView.superview as? FieldHost)?.placeholder.isHidden = !text.isEmpty
            // The text binding invalidates SwiftUI's sizeThatFits proposal.
            // A UIKit intrinsic-size publication would introduce a second
            // sizing route during the Form's live Dynamic Type relayout.
        }
        func textViewDidBeginEditing(_ textView: UITextView) {
            (textView.superview as? FieldHost)?.editingBegan()
        }
        func textViewDidEndEditing(_ textView: UITextView) { (textView.superview as? FieldHost)?.editingEnded() }
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n", let submit = parent.submit {
                (textView.superview as? FieldHost)?.desiredFocus = false
                submit(); parent.focus.wrappedValue = false; textView.resignFirstResponder(); return false
            }
            return true
        }
    }
}
#endif
