import SwiftUI

public struct ProportionalBar: View {
    public let fraction: Double
    public var body: some View {
        GeometryReader { geometry in
            Capsule().fill(YubaiColor.card)
            Capsule().fill(YubaiColor.brand).frame(width: geometry.size.width * min(1, max(0, fraction)))
        }.frame(height: YubaiSize.categoryBarHeight).accessibilityHidden(true)
    }
    public init(fraction: Double) {
        self.fraction = fraction
    }
}
