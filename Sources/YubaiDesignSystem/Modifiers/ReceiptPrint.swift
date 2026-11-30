import SwiftUI

private struct ReceiptPrint: ViewModifier {
    @Environment(\.yubaiReduceMotion) private var reduceMotion
    let highlighted: Bool
    let trigger: Int
    @ViewBuilder func body(content: Content) -> some View {
        if reduceMotion { content }
        else {
            content.keyframeAnimator(initialValue: CGFloat.zero, trigger: trigger) { line, offset in
                line.offset(y: highlighted ? offset : 0).opacity(highlighted ? 1 - Double(offset) / 24 : 1)
            } keyframes: { _ in
                MoveKeyframe(CGFloat(12))
                SpringKeyframe(CGFloat.zero, duration: YubaiMotion.durationReceiptPrint, spring: YubaiMotion.livelySpring)
            }
        }
    }
}

extension View {
    func receiptPrint(highlighted: Bool, trigger: Int) -> some View {
        modifier(ReceiptPrint(highlighted: highlighted, trigger: trigger))
    }
}
