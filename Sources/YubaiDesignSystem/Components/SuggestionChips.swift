import SwiftUI

public struct SuggestionChips: View {
    public let values: [String]
    public var selected: String? = nil
    public var identifierPrefix = "suggestion_"
    public let choose: (String) -> Void
    public var body: some View {
        ChipFlow(rowSpacing: YubaiSpace.gapGroup) { chips }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var chips: some View {
        ForEach(values, id: \.self) { value in
            CategoryChoiceChip(title: value, selected: selected == value) { choose(value) }
                .accessibilityIdentifier(identifierPrefix + value)
        }
    }
    public init(values: [String], selected: String? = nil, identifierPrefix: String = "suggestion_", choose: @escaping (String) -> Void) {
        self.values = values
        self.selected = selected
        self.identifierPrefix = identifierPrefix
        self.choose = choose
    }
}

public struct CategoryChoiceChip: View {
    public let title: String
    public var selected = false
    public var outlined = false
    public var prominent = false
    public let action: () -> Void
    public var body: some View {
        Button(action: action) {
            Text(title).yubaiFont(prominent ? YubaiFont.button : YubaiFont.callout, weight: prominent ? .semibold : nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, YubaiSpace.gapGroup).padding(.vertical, YubaiSpace.space8)
                .foregroundStyle(selected ? YubaiColor.onBrand : (outlined ? YubaiColor.brandInk : YubaiColor.label))
                .background(selected ? YubaiColor.brand : (outlined ? Color.clear : YubaiColor.raised), in: Capsule())
                .overlay { if outlined { Capsule().strokeBorder(YubaiColor.brand, lineWidth: YubaiSize.separator) } }
                .frame(minHeight: YubaiSize.tapMin).contentShape(Capsule())
        }.buttonStyle(PressButtonStyle()).accessibilityAddTraits(selected ? .isSelected : [])
    }
    public init(title: String, selected: Bool = false, outlined: Bool = false, prominent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.selected = selected
        self.outlined = outlined
        self.prominent = prominent
        self.action = action
    }
}
