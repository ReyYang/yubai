import SwiftUI

public struct ManualSheetHeader: View {
    @Environment(\.yubaiSheetSurface) private var inSheet
    @Environment(\.dynamicTypeSize) private var textSize
    public let title: String
    public var actionTitle = "保存"
    var actionImage: DS.Icon? = nil
    public var primary = true
    public var showsAction = true
    public var enabled = true
    public var cancelTitle = "取消"
    public var actionIdentifier: String? = nil
    public var cancelIdentifier = "cancelManualSheet"
    public let cancel: () -> Void
    public let action: () -> Void
    public var subtitle: String? = nil
    var subtitleIdentifier = ""
    var subtitleAction: (() -> Void)? = nil
    var preservesCancelIdentifier = false
    private var titleView: some View {
        Group {
            if let subtitle, let subtitleAction {
                Button(action: subtitleAction) {
                    VStack(spacing: 2) {
                        titleText
                        HStack(spacing: 2) {
                            Text(subtitle).fixedSize(horizontal: false, vertical: true).yubaiTextLineBox(YubaiFont.meta)
                            DSIconView(icon: .chevronDown, size: 9)
                        }.yubaiFont(YubaiFont.meta).foregroundStyle(YubaiColor.brandInk)
                    }.frame(minHeight: YubaiSize.tapMin).contentShape(Rectangle())
                }.accessibilityIdentifier(subtitleIdentifier)
            } else { titleText }
        }
    }
    private var titleText: some View {
        let font = ["记一笔", "改一笔", "改这笔"].contains(title) ? YubaiFont.entrySheetTitle : YubaiFont.navTitle
        // No enclosing line-box/min-height frame: the layout measures this
        // title itself at its placed width and leaves its height unspecified.
        return Text(title).yubaiFont(font).lineLimit(nil).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
    private var cancelButton: some View {
        let label = cancelTitle == "取消" ? "返回" : cancelTitle
        return Button(action: cancel) {
            Text(label).yubaiFont(YubaiFont.body).fixedSize()
                .padding(.horizontal, 16).frame(minHeight: 36).background(YubaiColor.card, in: Capsule())
                .frame(minHeight: 44).contentShape(Capsule())
        }.accessibilityIdentifier(!preservesCancelIdentifier && cancelIdentifier == "cancelManualSheet" ? "closeSheet" : cancelIdentifier)
    }
    @ViewBuilder private var actionButton: some View {
        if showsAction {
            Button(action: action) {
                HStack(spacing: 8) { if let actionImage { DSIconView(icon: actionImage, size: YubaiFont.body.size) }; Text(actionTitle).fixedSize() }
                    .yubaiFont(YubaiFont.body, weight: primary ? .medium : .regular)
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .foregroundStyle(primary ? YubaiColor.onBrand : YubaiColor.label)
                    .background(primary ? YubaiColor.brand : YubaiColor.card, in: Capsule())
                    .yubaiHitTarget()
            }.disabled(!enabled).opacity(enabled ? 1 : 0.4)
                .accessibilityIdentifier(actionIdentifier ?? (actionTitle == "导入" ? "importFromEntry" : "saveManualSheet"))
        } else { Color.clear.frame(width: .zero, height: .zero).accessibilityHidden(true) }
    }
    public var body: some View {
        SheetHeaderLayout(stacked: textSize.isAccessibilitySize) {
            if !inSheet || cancelTitle != "取消" { cancelButton }
            else { Color.clear.frame(width: .zero, height: .zero).accessibilityHidden(true) }
            titleView.multilineTextAlignment(.center)
            actionButton
        }.frame(minHeight: 48)
            .padding(.top, inSheet ? YubaiSpace.sheetHeaderTop : 0)
            .buttonStyle(PressButtonStyle())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(inSheet ? "nativeSheetHeader" : "")
            .accessibilityAction(.escape, cancel)
    }
    public init(title: String, actionTitle: String = "保存", actionImage: DS.Icon? = nil, primary: Bool = true, showsAction: Bool = true, enabled: Bool = true, cancelTitle: String = "取消", actionIdentifier: String? = nil, cancelIdentifier: String = "cancelManualSheet", cancel: @escaping () -> Void, action: @escaping () -> Void, subtitle: String? = nil, subtitleIdentifier: String = "", subtitleAction: (() -> Void)? = nil, preservesCancelIdentifier: Bool = false) {
        self.title = title
        self.actionTitle = actionTitle
        self.actionImage = actionImage
        self.primary = primary
        self.showsAction = showsAction
        self.enabled = enabled
        self.cancelTitle = cancelTitle
        self.actionIdentifier = actionIdentifier
        self.cancelIdentifier = cancelIdentifier
        self.cancel = cancel
        self.action = action
        self.subtitle = subtitle
        self.subtitleIdentifier = subtitleIdentifier
        self.subtitleAction = subtitleAction
        self.preservesCancelIdentifier = preservesCancelIdentifier
    }
}

private struct ManualSheetTop: ViewModifier {
    @Environment(\.yubaiSheetSurface) private var inSheet
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsDrawerDismiss) private var drawerDismiss
    let title: String
    let actionTitle: String
    let enabled: Bool
    let primary: Bool
    let cancelTitle: String
    let showsAction: Bool
    let actionIdentifier: String?
    let cancelAction: (() -> Void)?
    let action: () -> Void
    @ViewBuilder func body(content: Content) -> some View {
        if !inSheet && !showsAction { content }
        else { content.manualSheetNavigation().safeAreaInset(edge: .top, spacing: YubaiSpace.none) {
            ManualSheetHeader(title: title, actionTitle: actionTitle, primary: primary, showsAction: showsAction, enabled: enabled,
                              cancelTitle: cancelTitle, actionIdentifier: actionIdentifier,
                              cancel: {
                                  if let cancelAction { cancelAction() }
                                  else if let drawerDismiss { drawerDismiss() }
                                  else { dismiss() }
                              }, action: action)
                .padding(.horizontal, YubaiSpace.insetPage)
        } }
    }
}

extension View {
    public func manualSheetHeader(_ title: String, actionTitle: String = "好", primary: Bool = true, enabled: Bool = true, cancelTitle: String = "取消",
                           showsAction: Bool = true, actionIdentifier: String? = nil, cancel: (() -> Void)? = nil,
                           action: @escaping () -> Void = {}) -> some View {
        modifier(ManualSheetTop(title: title, actionTitle: actionTitle, enabled: enabled, primary: primary, cancelTitle: cancelTitle,
                                showsAction: showsAction, actionIdentifier: actionIdentifier, cancelAction: cancel, action: action))
    }
    public func manualSheetNavigation() -> some View {
        self.paperBackground().environment(\.yubaiFormSurface, true)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
    }
}
