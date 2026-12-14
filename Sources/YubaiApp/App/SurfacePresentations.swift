import SwiftUI
import YubaiDesignSystem
import Observation
#if os(iOS)
import UIKit
#endif

extension View {
    func yubaiSheetBackground() -> some View {
        environment(\.yubaiSheetSurface, true).environment(\.yubaiRootSurface, false)
            .environment(\.yubaiFormSurface, false)
            .modifier(LegacySheetDismissal())
            .modifier(SheetPresentationMetrics())
            .surfacePresentations()
            #if DEBUG && targetEnvironment(simulator) && os(iOS)
            // Modal accessibility may hide the root probe. Each sheet uses
            // this same read-only window probe on its own background surface.
            .background { if UITestSupport.script != nil { UITestDiagnostics() } }
            #endif
    }
}

/// Rows send a value to their surface. The live presentation attribute and its
/// state belong to this non-lazy host, never to a recycled List/ForEach child.
private struct SurfacePresentation: Identifiable, Hashable {
    let id = UUID()
    let content: AnyView
    var source: CGRect = .zero
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor @Observable fileprivate final class SurfacePresentationState {
    var sheet: SurfacePresentation?
    var popover: SurfacePresentation?
    var destination: SurfacePresentation?
}

/// Row callbacks hold only a weak handle to the host. A presented editor may
/// retain a row's save closure without forming a cycle back to its own state.
struct SurfacePresentations {
    fileprivate weak var host: SurfacePresentationState? = nil
    @MainActor func presentSheet<Content: View>(@ViewBuilder content: () -> Content) {
        guard let host else { assertionFailure("Missing stable presentation host"); return }
        host.sheet = SurfacePresentation(content: AnyView(content()))
    }
    @MainActor func dismissSheet() { host?.sheet = nil }
    @MainActor func presentPopover<Content: View>(from source: CGRect, @ViewBuilder content: () -> Content) {
        guard let host else { assertionFailure("Missing stable presentation host"); return }
        host.popover = SurfacePresentation(content: AnyView(content()), source: source)
    }
}

struct SurfaceNavigation {
    fileprivate weak var host: SurfacePresentationState? = nil
    /// This surface has a stack to push onto.
    var available: Bool { host != nil }
    @MainActor func push<Content: View>(@ViewBuilder content: () -> Content) {
        guard let host else { assertionFailure("Missing stable navigation host"); return }
        host.destination = SurfacePresentation(content: AnyView(content()))
    }
}

private struct SurfacePresentationsKey: EnvironmentKey { static let defaultValue = SurfacePresentations() }

private struct SurfaceNavigationKey: EnvironmentKey { static let defaultValue = SurfaceNavigation() }
extension EnvironmentValues {
    var surfacePresentations: SurfacePresentations {
        get { self[SurfacePresentationsKey.self] }
        set { self[SurfacePresentationsKey.self] = newValue }
    }
    var surfaceNavigation: SurfaceNavigation {
        get { self[SurfaceNavigationKey.self] }
        set { self[SurfaceNavigationKey.self] = newValue }
    }
}

private struct SurfacePresentationHost: ViewModifier {
    @Environment(AppStore.self) private var store
    @State private var presentations = SurfacePresentationState()
    @State private var frame = CGRect.zero
    func body(content: Content) -> some View {
        @Bindable var presentations = presentations
        content.environment(\.surfacePresentations, SurfacePresentations(host: presentations))
            .deferredGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame = $0 }
            .dsDrawerSheet(item: $presentations.sheet, style: .tall) { $0.content }
            .popover(item: $presentations.popover, attachmentAnchor: .rect(.rect(
                (presentations.popover?.source ?? .zero).offsetBy(dx: -frame.minX, dy: -frame.minY)))) { $0.content }
            .onChange(of: store.ledger.current.id) { _, _ in presentations.sheet = nil; presentations.popover = nil }
            .onChange(of: store.entry.entrySheet?.id) { _, id in
                if id != nil { presentations.sheet = nil; presentations.popover = nil }
            }
            .onChange(of: store.ledger.locked) { _, locked in
                if locked { presentations.sheet = nil; presentations.popover = nil }
            }
    }
}

private struct SurfaceNavigationHost: ViewModifier {
    @State private var navigation = SurfacePresentationState()
    func body(content: Content) -> some View {
        @Bindable var navigation = navigation
        content.environment(\.surfaceNavigation, SurfaceNavigation(host: navigation))
            .navigationDestination(item: $navigation.destination) { $0.content }
    }
}

extension View {
    // Apply only to page/form/sheet roots, outside their dynamic row builders.
    func surfacePresentations() -> some View { modifier(SurfacePresentationHost()) }
    func surfaceNavigation() -> some View { modifier(SurfaceNavigationHost()) }
    func editorForm() -> some View {
        self.formStyle(.grouped).scrollContentBackground(.hidden).paperBackground()
            .modifier(ScrollContentViewport())
            .environment(\.yubaiFormSurface, true)
            .environment(\.defaultMinListRowHeight, YubaiSize.rowSingle).scrollDismissesKeyboard(.interactively)
            .yubaiFont(YubaiFont.row).foregroundStyle(YubaiColor.label).tint(YubaiColor.brand).buttonStyle(TextLinkStyle())
            .surfacePresentations().surfaceNavigation()
    }
}
