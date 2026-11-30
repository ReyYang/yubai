#if DEBUG && targetEnvironment(simulator)
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// UI-test launch state and probes. The app installs them once at launch
/// (`UITestSupport.installDesignSystemHooks()`); the design system never reads
/// launch arguments or test infrastructure itself.
public enum DSUITestHooks {
    /// A valid, isolated UI script is running.
    nonisolated(unsafe) public static var isScripted = false
    nonisolated(unsafe) public static var reduceMotion = false
    nonisolated(unsafe) public static var keepsUndoReceipt = false
    #if os(iOS)
    /// The native probe placed in front of the paper drawing, keyed by its bamboo raster.
    nonisolated(unsafe) public static var paperSurface: ((String?) -> AnyView)?
    nonisolated(unsafe) public static var recordInputFocus: (@MainActor (String, UIWindow?) -> Void)?
    #endif
}
#endif
