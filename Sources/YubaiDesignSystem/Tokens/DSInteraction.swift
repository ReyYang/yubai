import Foundation

/// Interaction constants specified by the DS acceptance contract, not theme tokens.
/// Keep these here rather than inventing JSON tokens or scattering literals in components.
public enum DSInteraction {
    public static let reducedPressOpacity = 0.7
    public static let warningFraction = 0.85
    /// Long press that opens 常用 on 记一笔 (UIKit's default long-press time).
    static let holdDuration = 0.5
    // The generator reads the appearance scale from the float-card role usage.
    public static let floatScale = DSMotion.Role.floatCard.initialScale
}
