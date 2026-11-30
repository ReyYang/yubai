import SwiftUI

public struct InlineFieldError: View {
    public let message: String?
    public var body: some View {
        if let message {
            Text(message).yubaiFont(YubaiFont.callout).foregroundStyle(YubaiColor.amberInk)
                .padding(.leading, 16).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("inlineFieldError")
        }
    }
    public init(message: String?) {
        self.message = message
    }
}
