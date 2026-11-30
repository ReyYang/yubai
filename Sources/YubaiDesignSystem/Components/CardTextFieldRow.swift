import SwiftUI

/// The single form input: card row, fixed label column, focus and inline errors.
public struct CardTextFieldRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    public let title: String
    @Binding public var text: String
    public var placeholder = ""
    public var identifier = ""
    public var multiline = false
    public var numeric = false
    public var hidesValue = false
    public var leading: AnyView? = nil
    public var trailing: AnyView? = nil
    public var focus: FocusState<Bool>.Binding? = nil
    public var autofocus = false
    public var error: String? = nil
    public var submit: (() -> Void)? = nil
    @FocusState private var localFocus: Bool
    private var fieldFocus: FocusState<Bool>.Binding { focus ?? $localFocus }
    private var stacks: Bool { multiline || textSize.isAccessibilitySize }
    public var body: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space4) {
            let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: YubaiSpace.space8)) : AnyLayout(HStackLayout(spacing: YubaiSpace.space2))
            layout {
                if !title.isEmpty {
                    Text(title).yubaiFont(YubaiFont.body)
                        .foregroundStyle(error != nil ? YubaiColor.amberInk : fieldFocus.wrappedValue ? YubaiColor.brandInk : YubaiColor.label)
                        .frame(width: stacks ? nil : YubaiSize.fieldLabel, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: YubaiSpace.space8) {
                    if let leading { leading }
                    RowTextInput(text: $text, placeholder: placeholder, label: title.isEmpty ? placeholder : title,
                                 identifier: identifier, multiline: multiline, numeric: numeric, secure: hidesValue,
                                 focus: fieldFocus, autofocus: autofocus, submit: { submit?() })
                    if let trailing { trailing }
                }
            }.frame(minHeight: YubaiSize.buttonHeight).contentShape(Rectangle())
                .onTapGesture { fieldFocus.wrappedValue = true }
            if let error { InlineFieldError(message: error) }
        }.padding(.vertical, stacks ? YubaiSpace.space8 : YubaiSpace.none)
            #if os(macOS)
            .task { if autofocus { fieldFocus.wrappedValue = true } }
            #endif
    }
    public init(title: String, text: Binding<String>, placeholder: String = "", identifier: String = "", multiline: Bool = false, numeric: Bool = false, hidesValue: Bool = false, leading: AnyView? = nil, trailing: AnyView? = nil, focus: FocusState<Bool>.Binding? = nil, autofocus: Bool = false, error: String? = nil, submit: (() -> Void)? = nil) {
        self.title = title
        self._text = text
        self.placeholder = placeholder
        self.identifier = identifier
        self.multiline = multiline
        self.numeric = numeric
        self.hidesValue = hidesValue
        self.leading = leading
        self.trailing = trailing
        self.focus = focus
        self.autofocus = autofocus
        self.error = error
        self.submit = submit
    }
}
