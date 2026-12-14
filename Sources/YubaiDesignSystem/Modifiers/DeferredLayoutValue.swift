import SwiftUI
import YubaiCore

// `action` is passed on inside a new closure: handing the stored property over as is makes the Swift 5 mode
// compiler warn about a non-Sendable conversion, even though its type is already `@MainActor @Sendable`.
private struct DeferredGeometryChange<Value: Equatable>: ViewModifier {
    let transform: (GeometryProxy) -> Value
    let action: @MainActor @Sendable (Value) -> Void
    @State private var publication = DeferredLayoutValue<Value>()
    func body(content: Content) -> some View {
        content.onGeometryChange(for: Value.self, of: transform) { value in
            publication.submit(value) { action($0) }
        }.onDisappear { publication.cancel() }
    }
}

private struct DeferredPreferenceChange<Key: PreferenceKey>: ViewModifier where Key.Value: Equatable {
    let action: @MainActor @Sendable (Key.Value) -> Void
    @State private var publication = DeferredLayoutValue<Key.Value>()
    func body(content: Content) -> some View {
        // SwiftUI types this callback @Sendable but delivers it on the main thread, where the value lives.
        content.onPreferenceChange(Key.self) { value in
            MainActor.assumeIsolated { publication.submit(value) { action($0) } }
        }.onDisappear { publication.cancel() }
    }
}

extension View {
    public func deferredGeometryChange<Value: Equatable>(for type: Value.Type, of transform: @escaping (GeometryProxy) -> Value,
                                                 action: @escaping @MainActor @Sendable (Value) -> Void) -> some View {
        modifier(DeferredGeometryChange(transform: transform, action: action))
    }
    func deferredPreferenceChange<Key: PreferenceKey>(_ key: Key.Type, action: @escaping @MainActor @Sendable (Key.Value) -> Void) -> some View where Key.Value: Equatable {
        modifier(DeferredPreferenceChange<Key>(action: action))
    }
}

#if os(iOS)
private struct DeferredScrollGeometryChange<Value: Equatable>: ViewModifier {
    let transform: (ScrollGeometry) -> Value
    let action: @MainActor @Sendable (Value) -> Void
    @State private var publication = DeferredLayoutValue<Value>()
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Value.self, of: transform) { _, value in
            publication.submit(value) { action($0) }
        }.onDisappear { publication.cancel() }
    }
}

extension View {
    public func deferredScrollGeometryChange<Value: Equatable>(for type: Value.Type, of transform: @escaping (ScrollGeometry) -> Value,
                                                       action: @escaping @MainActor @Sendable (Value) -> Void) -> some View {
        modifier(DeferredScrollGeometryChange(transform: transform, action: action))
    }
}
#endif
