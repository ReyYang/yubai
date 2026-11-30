import SwiftUI

/// Only the paper casts a shadow; rows, chips and charts remain flat.
private struct PaperCardSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.yubaiFormSurface) private var formSurface
    @Environment(\.yubaiCardContent) private var insideCard
    #if os(iOS)
    @State private var shadowRasterFailed = false
    #endif
    let shape: S
    var background: Color?
    var flat = false
    private var castsShadow: Bool { !flat && !formSurface && !insideCard }
    func body(content: Content) -> some View {
        // Cover the paper's empty space without adding a gesture or an overlay
        // above nested controls. Decorative shadows stay outside the hit area.
        content.contentShape(.interaction, shape).environment(\.yubaiCardContent, true).background {
            Group {
                if castsShadow {
                    paperWithShadow
                } else { paper }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    @ViewBuilder private var paperWithShadow: some View {
        #if os(iOS)
        if let rounded = shape as? RoundedRectangle, !shadowRasterFailed {
            highlightedPaper.background {
                PaperShadowView(shape: rounded, scheme: scheme, increasedContrast: contrast == .increased) {
                    shadowRasterFailed = true
                }
            }
        } else {
            highlightedPaper.yubaiShadow(YubaiShadow.cardNear).yubaiShadow(YubaiShadow.card)
        }
        #else
        highlightedPaper.yubaiShadow(YubaiShadow.cardNear).yubaiShadow(YubaiShadow.card)
        #endif
    }
    private var highlightedPaper: some View {
        paper.overlay {
            if contrast != .increased {
                shape.strokeBorder(Color.white.opacity(scheme == .dark ? 10.0 / 255 : 179.0 / 255), lineWidth: 1)
                    .mask(alignment: .top) { Rectangle().frame(height: 2) }
            }
        }
    }
    private var paper: some View {
        shape.fill(background ?? (formSurface ? YubaiColor.card : insideCard ? YubaiColor.paperInset : YubaiColor.paperSheet))
            .overlay { if contrast == .increased && !insideCard { shape.strokeBorder(YubaiColor.separator, lineWidth: 1) } }
    }
}

extension View {
    public func paperCardSurface<S: InsettableShape>(in shape: S, background: Color? = nil, flat: Bool = false) -> some View {
        modifier(PaperCardSurface(shape: shape, background: background, flat: flat))
    }
}
