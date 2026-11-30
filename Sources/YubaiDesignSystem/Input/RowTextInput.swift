import SwiftUI

/// One field implementation for card rows, search and chat. The native editor
/// itself fills the target; no late accessibilityFrame override can be reset by
/// SwiftUI, and tapping the row's padding focuses that same editor.
struct RowTextInput: View {
    @Binding public var text: String
    public var placeholder: String
    public var label: String
    public var identifier: String
    public var multiline = false
    public var numeric = false
    public var secure = false
    var maximumLines = 6
    var verticalInset: CGFloat = 0
    public var style: YubaiFont.Style = YubaiFont.fieldValue
    public let focus: FocusState<Bool>.Binding
    public var search = false
    public var autofocus = false
    public var submit: (() -> Void)? = nil
    @Environment(\.isEnabled) private var enabled
    @Environment(\.yubaiMinimumTarget) private var minimum
    @Environment(\.yubaiRowInputSession) private var inputSession
    @State private var editingID = UUID()
    @ScaledMetric private var fontSize: CGFloat
    public init(text: Binding<String>, placeholder: String, label: String, identifier: String,
         multiline: Bool = false, numeric: Bool = false, secure: Bool = false,
         maximumLines: Int = 6, verticalInset: CGFloat = 0, style: YubaiFont.Style = YubaiFont.fieldValue,
         focus: FocusState<Bool>.Binding, search: Bool = false, autofocus: Bool = false, submit: (() -> Void)? = nil) {
        _text = text; self.placeholder = placeholder; self.label = label; self.identifier = identifier
        self.multiline = multiline; self.numeric = numeric; self.secure = secure
        self.maximumLines = maximumLines; self.verticalInset = verticalInset; self.style = style; self.focus = focus
        self.search = search; self.autofocus = autofocus; self.submit = submit
        _fontSize = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }
    public var body: some View {
        Group {
            #if os(iOS)
            NativeRowInput(text: $text, placeholder: placeholder, label: label, identifier: identifier,
                           multiline: multiline, numeric: numeric, secure: secure, maximumLines: maximumLines, verticalInset: verticalInset,
                           fontSize: fontSize, minimum: minimum, enabled: enabled, focus: focus,
                           preservesTextFocus: inputSession != nil || autofocus, editingChanged: { inputSession?.setEditing($0, id: editingID) }, search: search, autofocus: autofocus, submit: submit)
                // Register the same FocusState with SwiftUI as well as UIKit.
                // Otherwise a keyboard/detent relayout can clear an unowned
                // focus binding and updateUIView immediately resigns the field.
                .focused(focus)
            #else
            nativeFallback.textFieldStyle(.plain).yubaiFont(style).focused(focus)
                .onSubmit { submit?(); focus.wrappedValue = false }
                .accessibilityLabel(label).accessibilityIdentifier(identifier)
            #endif
        }.frame(maxWidth: .infinity, minHeight: minimum)
            .onDisappear { inputSession?.setEditing(false, id: editingID) }
            .contentShape(Rectangle())
            #if os(macOS)
            .onTapGesture { if enabled { focus.wrappedValue = true } }
            #endif
            .privacySensitive(secure)
            #if os(iOS)
            .background { if numeric { NumberKeyboardAccessory().frame(width: 0, height: 0) } }
            #endif
    }
    #if os(macOS)
    @ViewBuilder private var nativeFallback: some View {
        if secure { SecureField(placeholder, text: $text) }
        else { TextField(placeholder, text: $text, axis: multiline ? .vertical : .horizontal).lineLimit(multiline ? 1...maximumLines : 1...1) }
    }
    #endif
}
