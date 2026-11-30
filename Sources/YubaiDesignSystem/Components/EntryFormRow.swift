import SwiftUI

public struct EntryFormRow<Content: View>: View {
    public let title: String
    public let content: Content
    public init(title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: YubaiSpace.gapGroup) {
                Text(title).yubaiFont(YubaiFont.body).fixedSize()
                Spacer(minLength: YubaiSpace.none)
                content.fixedSize(horizontal: true, vertical: true)
            }
            VStack(alignment: .leading, spacing: YubaiSpace.space4) {
                Text(title).yubaiFont(YubaiFont.body).fixedSize()
                content.frame(maxWidth: .infinity, alignment: .trailing)
            }.padding(.vertical, 8)
        }.frame(minHeight: YubaiSize.rowSingle).yubaiFont(YubaiFont.body)
    }
}

public struct EntryFormDivider: View {
    public var body: some View { Rectangle().fill(YubaiColor.separator).frame(height: 1).accessibilityHidden(true) }
    public init() {}
}
