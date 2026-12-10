import Foundation

/// The weeks of a month as every calendar in the app draws them: Sunday first (日 一 二 三 四 五 六),
/// blank cells (`nil`) before day 1 and after the last day so each week has seven (YHU-13).
public enum MonthGrid {
    public static let weekdaySymbols = ["日", "一", "二", "三", "四", "五", "六"]

    public static func weeks(of month: Date, calendar: Calendar = Dates.calendar) -> [[Int?]] {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start,
              let days = calendar.range(of: .day, in: .month, for: start) else { return [] }
        let leading = calendar.component(.weekday, from: start) - 1
        var cells: [Int?] = Array(repeating: nil, count: leading) + days.map(Optional.some)
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<($0 + 7)]) }
    }
}
