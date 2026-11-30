import SwiftUI
import YubaiDesignSystem

extension YubaiSize {
    static func rootBottomPadding(for destination: Destination) -> CGFloat {
        #if os(macOS)
        destination == .ledger ? homeEntryPillHeight + YubaiSpace.gapSection : YubaiSpace.none
        #else
        floatingTabbarHeight + floatingTabbarBottom +
            (destination == .ledger ? homeEntryPillHeight + YubaiSpace.space12 : YubaiSpace.none)
        #endif
    }
}

private struct RootScrollMargins: ViewModifier {
    @Environment(\.yubaiToastClearance) private var clearance
    func body(content: Content) -> some View {
        content.contentMargins(.bottom, YubaiSpace.space16 + clearance, for: .scrollContent)
    }
}

private struct RootPaperBackground: ViewModifier {
    @Environment(AppStore.self) private var store
    func body(content: Content) -> some View {
        content.environment(\.yubaiRootSurface, true)
            .background { PaperCanvas(showsBamboo: true, bambooTrigger: store.entry.entrySaveTrigger) }
    }
}

extension View {
    func rootScrollContentMargins(for destination: Destination, reservesNavigation: Bool = true) -> some View {
        #if os(iOS)
        // Insetting content alone still lets rows rest underneath the floating
        // controls. Keep the clipped viewport above them at every scroll offset.
        self.modifier(MeasuredRootScroll(destination: destination, reservesNavigation: reservesNavigation))
        #else
        self.padding(.bottom, reservesNavigation ? YubaiSize.rootBottomPadding(for: destination) : YubaiSpace.none)
        #endif
    }
    func rootPageHeader<Header: View>(@ViewBuilder _ header: () -> Header) -> some View {
        VStack(spacing: 0) {
            // No fill of its own: the content below is a clipped sibling slot,
            // so the header never covers rows. A solid canvas bar painted over
            // the lit paper drew a hard seam; the paper now runs continuously
            // and the scroll edge fades into it (MeasuredRootScroll).
            header().padding(.horizontal, YubaiSpace.insetPage)
                .padding(.top, YubaiSpace.gapGroup).padding(.bottom, YubaiSpace.space8)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .accessibilityElement(children: .contain).accessibilityIdentifier("rootHeaderRegion")
                .zIndex(1)
            self.frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped().contentShape(Rectangle())
        }.modifier(RootPaperBackground())
    }
}

struct Page<Content: View>: View {
    let content: Content
    var spacing: CGFloat
    var topPadding: CGFloat
    var identifier: String
    var rootTab: Destination?
    init(spacing: CGFloat = YubaiSpace.gapSection, topPadding: CGFloat = YubaiSpace.insetPage, identifier: String = "", rootTab: Destination? = nil, @ViewBuilder content: () -> Content) {
        self.content = content(); self.spacing = spacing; self.topPadding = topPadding; self.identifier = identifier; self.rootTab = rootTab
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, YubaiSpace.insetPage).padding(.top, topPadding)
                .padding(.bottom, YubaiSpace.pageBottomSafe)
                .frame(maxWidth: 1080).frame(maxWidth: .infinity)
        }.rootTabScroll(rootTab).accessibilityElement(children: .contain).accessibilityIdentifier(identifier)
            .modifier(ScrollContentViewport()).scrollDismissesKeyboard(.interactively).yubaiFont(YubaiFont.body).foregroundStyle(YubaiColor.label).paperBackground()
            .surfacePresentations().surfaceNavigation()
    }
}

#if os(iOS)
private struct MeasuredRootScroll: ViewModifier {
    @Environment(\.yubaiRootNavigationHeight) private var navigationHeight
    let destination: Destination
    let reservesNavigation: Bool
    @State private var atEnd = false
    @State private var atTop = true
    private var bottom: CGFloat {
        reservesNavigation ? (navigationHeight > 0 ? navigationHeight : YubaiSize.rootBottomPadding(for: destination)) : 0
    }
    func body(content: Content) -> some View {
        content.modifier(RootScrollMargins())
            .scrollEdgeEffectHidden(true, for: .bottom)
            .scrollEdgeEffectHidden(true, for: .top)
            .scrollClipDisabled(false).modifier(ScrollContentViewport())
            .deferredScrollGeometryChange(for: Bool.self, of: { geometry in
                geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height + geometry.contentInsets.bottom - 1
            }) { atEnd = $0 }
            .deferredScrollGeometryChange(for: Bool.self, of: { geometry in
                geometry.contentOffset.y <= -geometry.contentInsets.top + 1
            }) { atTop = $0 }
            .mask { ScrollEdgeMask(fadesTop: !atTop, fadesBottom: !atEnd) }
            .padding(.bottom, bottom)
    }
}
#endif
