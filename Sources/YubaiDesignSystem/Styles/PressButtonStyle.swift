import SwiftUI

public struct PressButtonStyle: ButtonStyle {
    public func makeBody(configuration: Configuration) -> some View { TextLinkStyle().makeBody(configuration: configuration) }
    public init() {}
}
