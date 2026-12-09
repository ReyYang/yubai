import SwiftUI
import YubaiCore

public struct DSCalendarPopover: View {
    public let date: Date
    public let now: Date
    @Binding public var displayedMonth: Date
    public var repeats = false
    public var canRepeat = true
    public var onSelect: (Date) -> Void = { _ in }
    public var onRepeat: () -> Void = {}
    /// VoiceOver lands on the month title when the calendar pops out.
    public var titleFocus: AccessibilityFocusState<Bool>.Binding? = nil

    public static func initialMonth(for date: Date, now: Date) -> Date {
        monthStart(for: min(date, now))
    }

    private static func monthStart(for date: Date) -> Date {
        Dates.calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    private var calendar: Calendar { Dates.calendar }
    private var currentMonth: Date { Self.monthStart(for: now) }
    private var month: Date { displayedMonth }
    private var monthTitle: String {
        "\(calendar.component(.year, from: month))年\(calendar.component(.month, from: month))月"
    }

    public var body: some View {
        VStack(spacing: .zero) {
            HStack(spacing: .zero) {
                Text(monthTitle).dsText(DS.Font.tBody).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                    .dsAccessibilityFocus(titleFocus)
                Spacer(minLength: .zero)
                arrow(.back, offset: -1, label: "上个月")
                arrow(.chevron, offset: 1, label: "下个月")
            }
            .padding(.horizontal, DS.Space.s4)
            .frame(minHeight: EntrySpec.calendarHeader)

            calendarGrid
                .padding(.top, DS.Space.s4)

            DS.Color.separator.frame(height: DS.Stroke.hairline)
                .padding(.top, DS.Space.s8)
            HStack(spacing: DS.Space.s8) {
                quick("今天", offset: 0)
                quick("昨天", offset: -1)
                Spacer(minLength: .zero)
                if canRepeat {
                    chip("每月", icon: .subscription, selected: repeats, action: onRepeat)
                }
            }
            .padding(.top, EntrySpec.calendarGap)
        }
        .padding(.top, DS.Space.s12)
        .padding(.horizontal, EntrySpec.trailingPadding)
        .padding(.bottom, EntrySpec.trailingPadding)
        .frame(maxWidth: EntrySpec.calendarWidth)
        .dsSurface(DS.Color.raised, radius: DS.Radius.m)
        .dsShadow(DS.Shadow.float)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("日历")
    }

    private var calendarGrid: some View {
        let leading = calendar.component(.weekday, from: month) - 1
        let days = Array(calendar.range(of: .day, in: .month, for: month) ?? (1..<1))
        let cells: [Int?] = Array(repeating: nil, count: leading) + days.map(Optional.some)
        let trailing = (DSLayout.weekdays - (cells.count % DSLayout.weekdays)) % DSLayout.weekdays
        let padded = cells + Array(repeating: nil, count: trailing)
        let weeks = stride(from: 0, to: padded.count, by: DSLayout.weekdays).map { start in
            Array(padded[start..<(start + DSLayout.weekdays)])
        }
        return Grid(horizontalSpacing: .zero, verticalSpacing: .zero) {
            GridRow {
                ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { label in
                    Text(label).dsText(DS.Font.tTag).fontWeight(.regular)
                        .foregroundStyle(DS.Color.ink3)
                        .frame(maxWidth: .infinity, minHeight: DS.Space.s20)
                }
            }
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                GridRow {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        if let day {
                            dayCell(day, date: Dates.addDays(day - 1, to: month))
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: EntrySpec.calendarDay).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
    }

    private func arrow(_ icon: DS.Icon, offset: Int, label: String) -> some View {
        let disabled = offset > 0 && month >= currentMonth
        return Button {
            if let next = calendar.date(byAdding: .month, value: offset, to: month) {
                displayedMonth = next
            }
        } label: {
            icon.view(size: EntrySpec.routeIcon, color: disabled ? DS.Color.chevron : DS.Color.ink3)
                .frame(width: DS.Size.tapMin, height: EntrySpec.calendarHeader)
                .contentShape(Rectangle())
        }.buttonStyle(EntryTactileButtonStyle()).disabled(disabled).accessibilityLabel(label)
    }

    private func dayCell(_ day: Int, date value: Date) -> some View {
        let selected = calendar.isDate(value, inSameDayAs: date)
        let today = calendar.isDate(value, inSameDayAs: now)
        let future = Dates.day(value) > Dates.day(now)
        return Button { onSelect(value) } label: {
            Text(day.formatted()).dsText(DS.Font.tLabel).monospacedDigit()
                .fontWeight(selected || today ? .semibold : .regular)
                .frame(width: DS.Size.chipH, height: DS.Size.chipH)
                .foregroundStyle(future ? DS.Color.chevron : selected ? DS.Color.raised : DS.Color.ink)
                .background(selected && !future ? DS.Color.ink : .clear, in: Circle())
                .frame(maxWidth: .infinity, minHeight: EntrySpec.calendarDay)
                .contentShape(Rectangle())
        }
        .buttonStyle(EntryTactileButtonStyle())
        .disabled(future)
        .accessibilityLabel(monthTitle + "\(day)日")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func quick(_ title: String, offset: Int) -> some View {
        let value = Dates.addDays(offset, to: Dates.day(now))
        return chip(title, selected: calendar.isDate(date, inSameDayAs: value)) { onSelect(value) }
            .accessibilityIdentifier("entryQuick_" + title)
    }

    private func chip(_ title: String, icon: DS.Icon? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: EntrySpec.gap) {
                if let icon { icon.view(size: DS.Font.tLabel.size, color: selected ? DS.Color.ink : DS.Color.ink3) }
                Text(title).dsText(DS.Font.tPill).fontWeight(selected ? .semibold : .regular)
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? DS.Color.ink : DS.Color.ink2)
            .padding(.leading, icon == nil ? DS.Space.s12 : EntrySpec.compactPadding)
            .padding(.trailing, DS.Space.s12)
            .frame(minHeight: DS.Size.chipH)
            .dsPill(selected ? DS.Color.selected : DS.Color.surface)
        }
        .buttonStyle(EntryTactileButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    public init(date: Date, now: Date, displayedMonth: Binding<Date>, repeats: Bool = false, canRepeat: Bool = true, onSelect: @escaping (Date) -> Void = { _ in }, onRepeat: @escaping () -> Void = {}, titleFocus: AccessibilityFocusState<Bool>.Binding? = nil) {
        self.date = date
        self.now = now
        self._displayedMonth = displayedMonth
        self.repeats = repeats
        self.canRepeat = canRepeat
        self.onSelect = onSelect
        self.onRepeat = onRepeat
        self.titleFocus = titleFocus
    }
}
