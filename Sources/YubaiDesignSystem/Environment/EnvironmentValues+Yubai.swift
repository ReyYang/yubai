import SwiftUI
import Observation

private struct SheetSurfaceKey: EnvironmentKey { static let defaultValue = false }

private struct RootSurfaceKey: EnvironmentKey { static let defaultValue = false }

private struct FormSurfaceKey: EnvironmentKey { static let defaultValue = false }

private struct CardContentKey: EnvironmentKey { static let defaultValue = false }

private struct ButlerCardDismissKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }

private struct ZoomNamespaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }

private struct ToastClearanceKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

private struct PresentationScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

@Observable public final class RowInputSession {
    private(set) var editors: Set<UUID> = []
    public init() {}
    public var isEditing: Bool { !editors.isEmpty }
    func setEditing(_ editing: Bool, id: UUID) {
        guard editors.contains(id) != editing else { return }
        if editing { editors.insert(id) } else { editors.remove(id) }
    }
}

private struct RowInputSessionKey: EnvironmentKey { static let defaultValue: RowInputSession? = nil }

extension EnvironmentValues {
    var butlerCardDismiss: (() -> Void)? {
        get { self[ButlerCardDismissKey.self] }
        set { self[ButlerCardDismissKey.self] = newValue }
    }
    /// SwiftUI's system value is read-only; scripted tests opt in at the readers.
    public var yubaiReduceMotion: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if DSUITestHooks.reduceMotion { return true }
        #endif
        return accessibilityReduceMotion
    }
    public var yubaiSheetSurface: Bool { get { self[SheetSurfaceKey.self] } set { self[SheetSurfaceKey.self] = newValue } }
    public var yubaiRootSurface: Bool { get { self[RootSurfaceKey.self] } set { self[RootSurfaceKey.self] = newValue } }
    public var yubaiFormSurface: Bool { get { self[FormSurfaceKey.self] } set { self[FormSurfaceKey.self] = newValue } }
    var yubaiCardContent: Bool { get { self[CardContentKey.self] } set { self[CardContentKey.self] = newValue } }
    public var yubaiZoomNamespace: Namespace.ID? { get { self[ZoomNamespaceKey.self] } set { self[ZoomNamespaceKey.self] = newValue } }
    public var yubaiRootNavigationHeight: CGFloat { get { self[RootNavigationHeightKey.self] } set { self[RootNavigationHeightKey.self] = newValue } }
    public var yubaiToastClearance: CGFloat { get { self[ToastClearanceKey.self] } set { self[ToastClearanceKey.self] = newValue } }
    var yubaiPresentationScale: CGFloat { get { self[PresentationScaleKey.self] } set { self[PresentationScaleKey.self] = newValue } }
    public var yubaiRowInputSession: RowInputSession? { get { self[RowInputSessionKey.self] } set { self[RowInputSessionKey.self] = newValue } }
    var yubaiMinimumTarget: CGFloat { ceil(YubaiSize.tapMin / yubaiPresentationScale * 3) / 3 }
}

private struct RootNavigationHeightKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
