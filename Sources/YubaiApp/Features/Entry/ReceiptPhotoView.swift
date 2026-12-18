import SwiftUI
import UIKit
import YubaiCore
import YubaiDesignSystem

/// Canvas 录入信息 · 截图查看 R2/R3: the photo a 截图记 bill was read from, opened from 更多 while editing it.
/// Only the photo and a close button; always dark, so the photo reads the same in either appearance.
struct ReceiptPhotoView: View {
    let photo: Attachment
    let close: () -> Void
    @State private var image: UIImage?
    @State private var failed = false
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @Environment(\.dsReduceMotion) private var reduced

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
            Button(action: close) {
                DS.Icon.close.view(size: DS.Size.icon, color: DS.Color.ink)
                    .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                    .contentShape(Rectangle())
            }
            .padding(.leading, DS.Space.s8)
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("receiptPhotoClose")
        }
        .environment(\.colorScheme, .dark)
        .task(id: photo.id) { await load() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("receiptPhotoViewer")
    }

    @ViewBuilder private var content: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(scale * pinch)
                .offset(x: offset.width + drag.width, y: offset.height + drag.height)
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
                    if scale == 1 { offset = .zero }
                }
            }
    }

    /// Zoomed in, a drag moves the photo; at 1× a drag down puts it away.
    private var pan: some Gesture {
        DragGesture()
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                if scale > 1 {
                    offset.width += value.translation.width
                    offset.height += value.translation.height
                } else if value.translation.height > Self.closeDistance {
                    close()
                }
            }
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
        if let data, let loaded = UIImage(data: data) { image = loaded } else { failed = true }
    }
}
