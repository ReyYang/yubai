import SwiftUI

/// Self-drawn switch. VoiceOver reads it as a native switch.
public struct DSSwitch: View {
    public let title: String
    @Binding public var isOn: Bool
    public var showsTitle = true
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled
    public var body: some View {
        HStack(spacing: DS.Space.s12) {
            if showsTitle {
                Text(title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2)
                Spacer(minLength: .zero)
            }
            Button { isOn.toggle() } label: {
                Capsule(style: .continuous).fill(isOn ? DS.Color.accent : DS.Color.track)
                    .frame(width: DS.Size.switchW, height: DS.Size.switchH)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(DS.Color.knob).frame(width: DS.Size.switchKnob, height: DS.Size.switchKnob)
                            .dsShadow(DS.Shadow.near).padding(.horizontal, SettingsSpec.knobInset)
                    }
                    .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
            }
            .dsPressStyle()
            .opacity(enabled ? 1 : SettingsSpec.disabledOpacity)
            .animation(animationsEnabled ? DSMotion.animation(.control, reduceMotion: reduceMotionOverride ?? systemReduceMotion) : nil, value: isOn)
        }
        .frame(minHeight: DS.Size.tapMin)
        .sensoryFeedback(DSMotion.Haptic.toggle, trigger: isOn)
        .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
    }
    public init(title: String, isOn: Binding<Bool>, showsTitle: Bool = true) {
        self.title = title
        self._isOn = isOn
        self.showsTitle = showsTitle
    }
}
