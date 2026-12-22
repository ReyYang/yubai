import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Canvas 录入信息 · 截图查看 R2/R3: the photo a 截图记 bill was read from, opened from 更多 while editing it.
/// Only the photo and a close button; always dark, so the photo reads the same in either appearance.
struct ReceiptPhotoView: View {
    let photo: Attachment
    let close: () -> Void
    @State private var image: Image?
    @State private var failed = false
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    /// The page's size: how far a zoomed photo may move before its edge would leave the screen.
    @State private var bounds: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @Environment(\.dsReduceMotion) private var reduced
    @AccessibilityFocusState private var closeFocused: Bool

    private static let maxScale: CGFloat = 4
    private static let doubleTapScale: CGFloat = 2.5
    /// How far a downward drag at 1× has to travel before letting go closes the page.
    private static let closeDistance: CGFloat = 120

    var body: some View {
        ZStack(alignment: .topLeading) {
            DS.Color.bg.ignoresSafeArea()
                .opacity(scale == 1 ? 1 - min(max(drag.height, 0) / (Self.closeDistance * 3), 0.4) : 1)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: CGSize.self, of: \.size) { bounds = $0 }
            Button(action: close) {
                DS.Icon.close.view(size: DS.Size.icon, color: DS.Color.ink)
                    .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                    .contentShape(Rectangle())
            }
            .padding(.leading, DS.Space.s8)
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("receiptPhotoClose")
            .accessibilityFocused($closeFocused)
        }
        .environment(\.colorScheme, .dark)
        .task(id: photo.id) { await load() }
        .onAppear { closeFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("receiptPhotoViewer")
        .accessibilityAction(.escape) { close() }
    }

    @ViewBuilder private var content: some View {
        if let image {
            image
                .resizable()
                .scaledToFit()
                .scaleEffect(scale * pinch)
                .offset(clamped(CGSize(width: offset.width + drag.width, height: offset.height + drag.height), scale: scale * pinch))
                .gesture(zoom.simultaneously(with: pan))
                .onTapGesture(count: 2) { toggleZoom() }
                .accessibilityLabel("截图")
                .accessibilityAddTraits(.isImage)
                .accessibilityAction(named: scale > 1 ? "缩小" : "放大") { toggleZoom() }
        } else if failed {
            DS.Icon.fileDamage.view(size: DS.Size.icon, color: DS.Color.ink3)
                .accessibilityLabel("截图读不出来")
        }
    }

    private var zoom: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) {
                    scale = min(max(scale * value.magnification, 1), Self.maxScale)
                    offset = clamped(offset, scale: scale)
                }
            }
    }

    /// Zoomed in, a drag moves the photo; at 1× a drag down puts it away.
    private var pan: some Gesture {
        DragGesture()
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                if scale > 1 {
                    offset = clamped(CGSize(width: offset.width + value.translation.width,
                                            height: offset.height + value.translation.height), scale: scale)
                } else if value.translation.height > Self.closeDistance {
                    close()
                }
            }
    }

    /// Keeps a zoomed photo covering the page: it can move by the part that overflows, never further.
    /// At 1× it stays free, so the downward drag that closes the page can follow the finger.
    private func clamped(_ proposed: CGSize, scale: CGFloat) -> CGSize {
        guard scale > 1 else { return scale == 1 && proposed.height > 0 ? CGSize(width: 0, height: proposed.height) : .zero }
        let x = bounds.width * (scale - 1) / 2, y = bounds.height * (scale - 1) / 2
        return CGSize(width: min(max(proposed.width, -x), x), height: min(max(proposed.height, -y), y))
    }

    private func toggleZoom() {
        withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) {
            scale = scale > 1 ? 1 : Self.doubleTapScale
            offset = .zero
        }
    }

    private func load() async {
        let photo = photo
        let data = try? await Task.detached(priority: .userInitiated) { try photo.loadData() }.value
        if let data, let loaded = ReceiptPhotoImage.image(data) { image = loaded } else { failed = true }
    }
}
