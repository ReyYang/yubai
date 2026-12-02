import SwiftUI

/// Batch C1 (旧页面重画 · 第一轮): numbers the canvas draws that have no design token yet.
enum RedrawSpec {
    /// Crossfades that replace content in place: the primary button ignores taps this long. canvas C1-Spec / M42-Open
    static let crossfadeGuard: TimeInterval = 0.25
}

/// M42: after `trigger` changes, the control ignores taps for `RedrawSpec.crossfadeGuard`, so a quick
/// second tap cannot act on content that is still crossfading in. Only this modifier re-evaluates.
struct CrossfadeTapGuard<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    @State private var blocked = false
    @State private var release: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!blocked)
            .onChange(of: trigger) { _, _ in
                blocked = true
                release?.cancel()
                release = Task {
                    do { try await Task.sleep(for: .seconds(RedrawSpec.crossfadeGuard)) } catch { return }
                    blocked = false
                }
            }
    }
}
