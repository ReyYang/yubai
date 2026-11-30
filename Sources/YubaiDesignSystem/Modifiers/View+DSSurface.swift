import SwiftUI

extension View {
    /// Keep the CSS box model: padding → background → clipShape → optional shadow.
    public func dsSurface(_ color: Color, radius: CGFloat, padding: EdgeInsets? = nil) -> some View {
        self.padding(padding ?? EdgeInsets())
            .background(color)
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
    public func dsCard() -> some View {
        dsSurface(DS.Color.raised, radius: DS.Radius.m,
                  padding: EdgeInsets(top: DS.Space.s16, leading: DS.Space.s16, bottom: DS.Space.s16, trailing: DS.Space.s16))
    }
    public func dsPill(_ color: Color = DS.Color.surface, padding: EdgeInsets? = nil) -> some View {
        self.padding(padding ?? EdgeInsets()).background(color).clipShape(Capsule(style: .continuous))
    }
    public func dsShadow(_ shadow: DS.Shadow) -> some View {
        self.shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
    }
    @ViewBuilder func dsBarMaterial<S: Shape>(in shape: S) -> some View {
        #if os(iOS)
        if #available(iOS 26, *) { glassEffect(.regular, in: shape) }
        else { background(DS.Material.bar.fallback, in: shape) }
        #else
        background(DS.Material.bar.fallback, in: shape)
        #endif
    }
    public func dsFillWidth() -> some View { frame(maxWidth: .infinity, alignment: .leading) }
}
