import SwiftUI

public struct EntryAmountCursor: View {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    @State private var visible = true
    public var body: some View {
        Rectangle().fill(YubaiColor.brand).frame(width: 2, height: 34)
            .opacity(visible || reduceMotion ? 1 : 0).accessibilityHidden(true)
            .task(id: reduceMotion) {
                visible = true; guard !reduceMotion else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                    visible.toggle()
                }
            }
    }
    public init() {}
}
