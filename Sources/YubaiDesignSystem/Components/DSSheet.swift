import SwiftUI

public struct DSSheet<Content: View>: View {
    public let title: String
    @ViewBuilder public var content: () -> Content
    public var body: some View {
        VStack(spacing: DS.Space.s16) {
            Text(title).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                .frame(maxWidth: .infinity, minHeight: DS.Size.tapMin)
            content()
        }.padding(DS.Space.s16).dsFillWidth().background(DS.Color.bg)
    }
    public init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }
}

private struct DSSheetPresenter<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let sheetContent: () -> SheetContent
    @State private var contentHeight = DS.Size.buttonH
    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            sheetContent().fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if height > 0 { contentHeight = height }
                }
                .presentationDetents([.height(contentHeight)])
                .presentationCornerRadius(DS.Radius.sheet)
                .presentationBackground(DS.Color.bg)
                .presentationDragIndicator(.visible)
        }
    }
}

extension View {
    public func dsSheet<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        modifier(DSSheetPresenter(isPresented: isPresented, sheetContent: content))
    }
}
