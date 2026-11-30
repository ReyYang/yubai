import SwiftUI

extension View {
    @ViewBuilder public func uiTestAccessibilityValue(_ value: @autoclosure () -> String) -> some View {
        #if DEBUG && targetEnvironment(simulator)
        if DSUITestHooks.isScripted { self.accessibilityValue(value()) } else { self }
        #else
        self
        #endif
    }
    @ViewBuilder public func uiTestAccessibilityValue(_ value: @autoclosure () -> String, appendingTo productionValue: String) -> some View {
        #if DEBUG && targetEnvironment(simulator)
        if DSUITestHooks.isScripted { self.accessibilityValue(productionValue + "; " + value()) }
        else { self.accessibilityValue(productionValue) }
        #else
        self.accessibilityValue(productionValue)
        #endif
    }
}
