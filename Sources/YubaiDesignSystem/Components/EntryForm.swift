import SwiftUI

/// The four entry surfaces use this form; their state and commit operations stay with their owners.
public struct EntryForm<Content: View>: View {
    public let title: String
    public var actionTitle = "好"
    var actionImage: DS.Icon? = nil
    public var primary = true
    public var showsAction = true
    public var enabled = true
    public var actionIdentifier: String? = nil
    public var scrollIdentifier = "entryFormScroll"
    public var cancelTitle = "取消"
    public var cancelIdentifier = "cancelManualSheet"
    public let cancel: () -> Void
    public let save: () -> Void
    var headerSubtitle: String? = nil
    var subtitleAction: (() -> Void)? = nil
    var compactHeader = false
    @ViewBuilder public var content: () -> Content
    public var body: some View {
        VStack(spacing: YubaiSpace.none) {
            ManualSheetHeader(title: title, actionTitle: actionTitle, actionImage: actionImage, primary: primary,
                              showsAction: showsAction, enabled: enabled, cancelTitle: cancelTitle, actionIdentifier: actionIdentifier,
                              cancelIdentifier: cancelIdentifier, cancel: cancel, action: save,
                              subtitle: headerSubtitle, subtitleIdentifier: "entrySessionSummary", subtitleAction: subtitleAction,
                              preservesCancelIdentifier: headerSubtitle != nil)
                .dynamicTypeSize(...(compactHeader ? DynamicTypeSize.xxxLarge : .accessibility5))
                .padding(.horizontal, YubaiSpace.insetPage)
            ScrollView {
                VStack(alignment: .leading, spacing: YubaiSpace.gapGroup, content: content)
                    .padding(.horizontal, YubaiSpace.insetPage).padding(.top, YubaiSpace.gapGroup).padding(.bottom, YubaiSpace.gapSection)
                    .frame(maxWidth: 620).frame(maxWidth: .infinity)
            }.modifier(ScrollContentViewport()).scrollDismissesKeyboard(.interactively).accessibilityElement(children: .contain).accessibilityIdentifier(scrollIdentifier)
        }.accessibilityElement(children: .contain)
    }
    public init(title: String, actionTitle: String = "好", actionImage: DS.Icon? = nil, primary: Bool = true, showsAction: Bool = true, enabled: Bool = true, actionIdentifier: String? = nil, scrollIdentifier: String = "entryFormScroll", cancelTitle: String = "取消", cancelIdentifier: String = "cancelManualSheet", cancel: @escaping () -> Void, save: @escaping () -> Void, headerSubtitle: String? = nil, subtitleAction: (() -> Void)? = nil, compactHeader: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.actionTitle = actionTitle
        self.actionImage = actionImage
        self.primary = primary
        self.showsAction = showsAction
        self.enabled = enabled
        self.actionIdentifier = actionIdentifier
        self.scrollIdentifier = scrollIdentifier
        self.cancelTitle = cancelTitle
        self.cancelIdentifier = cancelIdentifier
        self.cancel = cancel
        self.save = save
        self.headerSubtitle = headerSubtitle
        self.subtitleAction = subtitleAction
        self.compactHeader = compactHeader
        self.content = content
    }
}
