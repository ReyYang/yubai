import SwiftUI

public struct DSFloatingMenu: View {
    public var onEdit: () -> Void = {}
    public var onRecategorize: () -> Void = {}
    public var onDuplicate: () -> Void = {}
    public var onDelete: () -> Void = {}
    public var recategorizationEnabled = true
    public var body: some View {
        VStack(spacing: 0) {
            item("编辑", action: onEdit).accessibilityIdentifier("entryDetailEdit")
            item("改分类", action: onRecategorize).accessibilityIdentifier("entryDetailRecategorize")
                .disabled(!recategorizationEnabled)
            item("再记一笔一样的", action: onDuplicate)
            item("删除", warning: true, action: onDelete).accessibilityIdentifier("deleteEntryDetail")
                .padding(.top, HomeSpec.gap6)
                .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
        }.padding(.vertical, HomeSpec.gap6).frame(width: DS.Size.menuW)
            .background(DS.Color.raised).clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous)).dsShadow(DS.Shadow.float)
    }
    private func item(_ title: String, warning: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).dsText(DS.Font.tBody)
                .foregroundStyle(warning ? DS.Color.warnInk : DS.Color.ink)
                .dsFillWidth().frame(minHeight: DS.Size.tapMin).padding(.horizontal, DS.Space.s16)
        }.dsPressStyle()
    }
    public init(onEdit: @escaping () -> Void = {}, onRecategorize: @escaping () -> Void = {}, onDuplicate: @escaping () -> Void = {}, onDelete: @escaping () -> Void = {}, recategorizationEnabled: Bool = true) {
        self.onEdit = onEdit
        self.onRecategorize = onRecategorize
        self.onDuplicate = onDuplicate
        self.onDelete = onDelete
        self.recategorizationEnabled = recategorizationEnabled
    }
}
