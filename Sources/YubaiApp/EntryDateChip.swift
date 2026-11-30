import SwiftUI
import YubaiCore
import YubaiDesignSystem

struct EntryDateRow: View {
    @Binding var date: Date
    var showsTime = false
    private var today: Date { Dates.now }
    private func choose(_ day: Date) {
        let c = Dates.calendar
        date = c.date(bySettingHour: c.component(.hour, from: date), minute: c.component(.minute, from: date), second: c.component(.second, from: date), of: day)!
    }
    var body: some View {
        EntryFormRow(title: showsTime ? "时间" : "日期") {
            EntryChipLayout(spacing: 6, rowSpacing: 6) {
                dayChip("今天", day: today)
                dayChip("昨天", day: Dates.addDays(-1, to: today))
                EntryDateChip(date: $date, iconOnly: true)
                if showsTime { EntryDateChip(date: $date, time: true) }
            }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: 300, alignment: .trailing)
        }
    }
    private func dayChip(_ title: String, day: Date) -> some View {
        let selected = Dates.calendar.isDate(date, inSameDayAs: day)
        return Button { choose(day) } label: {
            Text(title).fixedSize().yubaiFont(YubaiFont.callout)
                .padding(.horizontal, 12).frame(height: 32)
                .background(selected ? YubaiColor.selected : YubaiColor.raised, in: Capsule())
                .overlay { if selected { Capsule().strokeBorder(YubaiColor.brand, lineWidth: 1.5) } }.yubaiHitTarget()
        }.buttonStyle(PressButtonStyle()).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct EntryDateChip: View {
    @Environment(\.surfacePresentations) private var presentations
    @Binding var date: Date
    var time = false
    var iconOnly = false
    var inTray = false
    var allowsFuture = true
    var identifier = ""
    var body: some View {
        Button {
            presentations.presentSheet { EntryDateSheet(date: $date, time: time, allowsFuture: allowsFuture, latestDate: Dates.now) }
        } label: {
            Group {
                if iconOnly { DSIconView(icon: .cycle, size: YubaiFont.callout.size).frame(width: YubaiSize.headerIcon) }
                else if inTray && !time { Label(ManualBookkeeping.dayLabel(date), icon: .cycle, size: YubaiFont.callout.size).fixedSize() }
                else { Text(time ? date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) : ManualBookkeeping.dayLabel(date)).fixedSize() }
            }
                .yubaiFont(time ? YubaiFont.amountSmall : YubaiFont.callout)
                .padding(.horizontal, YubaiSpace.gapGroup).frame(minHeight: inTray ? YubaiSize.trayChip : YubaiSize.chipHeight).background(inTray ? YubaiColor.keyFn : YubaiColor.raised, in: Capsule())
                .yubaiHitTarget()
        }.accessibilityLabel(iconOnly ? "选别的日子" : time ? "时间" : "日期").accessibilityValue(time ? date.formatted(.dateTime.hour().minute()) : ManualBookkeeping.dayLabel(date))
            .accessibilityIdentifier(identifier.isEmpty ? (time ? "entryTimeChip" : "entryDatePicker") : identifier).buttonStyle(PressButtonStyle())
    }
}

private struct EntryDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var date: Date
    let time: Bool
    let allowsFuture: Bool
    let latestDate: Date
    @State private var draft: Date

    init(date: Binding<Date>, time: Bool, allowsFuture: Bool, latestDate: Date) {
        _date = date
        _draft = State(initialValue: date.wrappedValue)
        self.time = time
        self.allowsFuture = allowsFuture
        self.latestDate = latestDate
    }
    var body: some View {
        ScrollView {
            Group {
                if time {
                    DatePicker("时间", selection: $draft, in: Date.distantPast...(allowsFuture ? Date.distantFuture : latestDate), displayedComponents: .hourAndMinute)
                        .labelsHidden().accessibilityIdentifier("entryTimePicker")
                } else {
                    EntryCalendarView(selection: $draft, today: latestDate, bounds: allowsFuture ? nil : Date.distantPast...latestDate)
                }
            }.padding(.horizontal, YubaiSpace.insetCard).padding(.top, YubaiSpace.insetCard).padding(.bottom, YubaiSpace.gapSection)
        }.transaction { $0.animation = nil }
            .manualSheetHeader(time ? "时间" : "日期", actionTitle: "好", actionIdentifier: "entryDateDone", cancel: { dismiss() }, action: { date = draft; dismiss() })
            // 68 header + 16 + 44 month + 8 + 7 × 44 rows + 6 × 4 + 24 = 492 ≤ 520:
            // a six-week month's last row is never cut at the default text size.
            .yubaiSheetBackground().presentationDetents(time ? [.medium, .large] : [.height(YubaiSize.sheet520), .large])
    }
}
