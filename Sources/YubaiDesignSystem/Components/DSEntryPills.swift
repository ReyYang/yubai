import SwiftUI

public struct DSEntryPills: View {
    public enum Exception: String, CaseIterable { case none = "", reserve = "走机动余钱", reimburse = "待报销", split = "待 AA" }
    public let account: String
    public var day = "今天"
    public var calendarOpen = false
    @Binding public var repeats: Bool
    @Binding public var exception: Exception
    public var repeatDay: Int
    var onAccount: () -> Void = {}
    public var onCalendar: () -> Void = {}

    public var body: some View {
        FlowLayout {
            pill(account, icon: .acctDebit, action: onAccount)
            pill(repeats ? "\(day) · 每月 \(repeatDay) 日" : day,
                 icon: repeats ? .subscription : .time, selected: calendarOpen, strong: repeats, action: onCalendar)
            pill(exception == .none ? "更多" : exception.rawValue, icon: .more,
                 strong: exception != .none, iconOnly: exception == .none) {
                let all = Exception.allCases
                exception = all[((all.firstIndex(of: exception) ?? 0) + 1) % all.count]
                if exception != .none { repeats = false }
            }
        }
    }

    private func pill(_ title: String, icon: DS.Icon, selected: Bool = false, strong: Bool = false,
                      iconOnly: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Space.s4) {
                icon.view(size: DS.Font.tLabel.size, color: DS.Color.ink3)
                if !iconOnly {
                    Text(title).dsText(DS.Font.tPill).monospacedDigit()
                        .fontWeight(selected || strong ? .semibold : .regular)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .lineLimit(1)
            .foregroundStyle(selected || strong ? DS.Color.ink : DS.Color.ink2)
            .padding(.leading, iconOnly ? EntrySpec.iconOnlyPadding : EntrySpec.pillLeading)
            .padding(.trailing, iconOnly ? EntrySpec.iconOnlyPadding : EntrySpec.trailingPadding)
            .frame(minWidth: DS.Size.pillH, minHeight: DS.Size.pillH)
            .dsPill(selected ? DS.Color.selected : DS.Color.surface)
        }.dsPressStyle().accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
    }
    public init(account: String, day: String = "今天", calendarOpen: Bool = false, repeats: Binding<Bool>, exception: Binding<Exception>, repeatDay: Int, onAccount: @escaping () -> Void = {}, onCalendar: @escaping () -> Void = {}) {
        self.account = account
        self.day = day
        self.calendarOpen = calendarOpen
        self._repeats = repeats
        self._exception = exception
        self.repeatDay = repeatDay
        self.onAccount = onAccount
        self.onCalendar = onCalendar
    }
}
