import SwiftUI
import YubaiCore

/// 月历：今天描边，未来日期变灰但仍可选；拆分可传入原差额的日期范围。
public struct EntryCalendarView: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding public var selection: Date
    public let today: Date
    public var bounds: ClosedRange<Date>? = nil
    public var identifier = "entryCalendar"
    var customHeader: ((Binding<Date>) -> AnyView)? = nil
    @State private var month: Date
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .callout) private var dayWidth = YubaiSize.tapMin

    public init(selection: Binding<Date>, today: Date, bounds: ClosedRange<Date>? = nil, identifier: String = "entryCalendar",
         customHeader: ((Binding<Date>) -> AnyView)? = nil) {
        _selection = selection; self.today = today; self.bounds = bounds; self.identifier = identifier
        self.customHeader = customHeader
        _month = State(initialValue: Dates.calendar.dateInterval(of: .month, for: selection.wrappedValue)!.start)
    }
    private var monthTitle: String {
        "\(Dates.calendar.component(.year, from: month))年\(Dates.calendar.component(.month, from: month))月"
    }
    /// Unified Sunday-first week across the app.
    private static let weekdays = MonthGrid.weekdaySymbols
    private var leading: Int { (Dates.calendar.component(.weekday, from: month) - 1) % 7 }
    private var count: Int { Dates.calendar.range(of: .day, in: .month, for: month)?.count ?? 0 }
    private var cell: CGFloat { max(dayWidth, YubaiSize.tapMin) }
    /// Seven full columns fit: spread them edge to edge. Otherwise (accessibility
    /// sizes, narrow cards) keep fixed targets and scroll horizontally.
    private var spreads: Bool { !textSize.isAccessibilitySize && (width == 0 || width >= cell * 7 + YubaiSpace.space4 * 6) }
    public var body: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space8) {
            if let customHeader { customHeader($month) } else { monthHeader }
            if spreads {
                grid(GridItem(.flexible(minimum: cell), spacing: YubaiSpace.space4)).frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    grid(GridItem(.fixed(cell), spacing: YubaiSpace.space4)).frame(minWidth: cell * 7 + YubaiSpace.space4 * 6)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .accessibilityElement(children: .contain).accessibilityIdentifier(identifier)
    }
    private func grid(_ column: GridItem) -> some View {
        let totalCells = leading + count
        let weekCount = (totalCells + 6) / 7
        return Grid(horizontalSpacing: YubaiSpace.space4, verticalSpacing: YubaiSpace.space4) {
            GridRow {
                ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day).yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary)
                        .frame(maxWidth: .infinity, minHeight: YubaiSize.tapMin)
                }
            }
            ForEach(0..<weekCount, id: \.self) { week in
                GridRow {
                    ForEach(0..<7, id: \.self) { column in
                        let index = week * 7 + column
                        if index < leading || index >= totalCells {
                            Color.clear.frame(height: dayWidth).accessibilityHidden(true)
                        } else {
                            dayButton(Dates.addDays(index - leading, to: month))
                        }
                    }
                }
            }
        }
    }
    private var monthHeader: some View {
        HStack(spacing: YubaiSpace.space8) {
            Text(monthTitle).yubaiFont(YubaiFont.rowTitle, weight: .semibold).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: YubaiSpace.space8)
            monthButton(-1, icon: .back, label: "上个月")
            monthButton(1, icon: .chevron, label: "下个月")
        }
    }
    /// A month with no day inside `bounds` cannot be paged to (导入核对 cannot go past today).
    private func reachable(_ offset: Int) -> Bool {
        guard let bounds else { return true }
        let target = Dates.addMonths(offset, to: month)
        guard let interval = Dates.calendar.dateInterval(of: .month, for: target) else { return true }
        return interval.start <= Dates.day(bounds.upperBound) && interval.end > Dates.day(bounds.lowerBound)
    }
    private func monthButton(_ offset: Int, icon: DS.Icon, label: String) -> some View {
        let enabled = reachable(offset)
        return Button { month = Dates.addMonths(offset, to: month) } label: {
            DSIconView(icon: icon, size: YubaiFont.callout.size, color: enabled ? nil : YubaiColor.labelSecondary)
                .frame(width: YubaiSize.tapMin, height: YubaiSize.tapMin).contentShape(Rectangle())
        }.buttonStyle(PressButtonStyle()).disabled(!enabled).accessibilityLabel(label)
            .accessibilityIdentifier(identifier + (offset < 0 ? "Previous" : "Next"))
    }
    private func dayButton(_ day: Date) -> some View {
        let selected = Dates.calendar.isDate(day, inSameDayAs: selection)
        let current = Dates.calendar.isDate(day, inSameDayAs: today)
        let future = day > Dates.day(today)
        let allowed = bounds.map { day >= Dates.day($0.lowerBound) && day <= Dates.day($0.upperBound) } ?? true
        return Button { choose(day) } label: {
            Text("\(Dates.calendar.component(.day, from: day))").yubaiFont(YubaiFont.row)
                .foregroundStyle(selected ? YubaiColor.canvas : future || !allowed ? YubaiColor.labelSecondary : YubaiColor.label)
                // The column may be wider than a day: Circle insets to the
                // shorter side, so the mark stays a dayWidth circle, centred.
                .frame(maxWidth: .infinity).frame(height: dayWidth)
                .background { if selected { Circle().fill(YubaiColor.label) } }
                .overlay { if current { Circle().strokeBorder(YubaiColor.brand, lineWidth: YubaiSize.lineWidth) } }
                .contentShape(Rectangle())
        }.buttonStyle(PressButtonStyle()).disabled(!allowed).opacity(allowed ? 1 : 0.4)
            .accessibilityLabel(Dates.monthDay(day)).accessibilityValue(future ? "未来" : "")
            .accessibilityAddTraits(selected ? .isSelected : []).accessibilityIdentifier(identifier + "Day_" + Dates.text(day))
    }
    private func choose(_ day: Date) {
        let calendar = Dates.calendar
        selection = calendar.date(bySettingHour: calendar.component(.hour, from: selection), minute: calendar.component(.minute, from: selection),
                                  second: calendar.component(.second, from: selection), of: day) ?? day
    }
}
