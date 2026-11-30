import Foundation

/// Text for settings values. Pure, so list entries and their tests read the same strings the app shows.
public enum SettingsFormat {
    /// An amount, or dots while amounts are hidden.
    public static func money(_ cents: Int64, hidden: Bool) -> String { hidden ? "••••" : Money.text(cents, currency: false) }
    /// A balance that can go below zero, with a typographic minus like 全景 · 资产.
    public static func signedMoney(_ cents: Int64, hidden: Bool) -> String { money(cents, hidden: hidden).replacingOccurrences(of: "-", with: "\u{2212}") }

    public static func cycleDay(_ day: Int) -> String { day == CycleStart.lastDay ? "每月最后一天" : "每月 \(day) 日" }

    public static func monthDay(_ date: Date) -> String {
        let parts = Dates.calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)." + String(format: "%02d", parts.day ?? 0)
    }

    public static func appearance(_ value: String) -> String {
        switch value {
        case "light": "浅色"
        case "dark": "深色"
        default: "跟随系统"
        }
    }

    public static func noticeCount(_ preferences: Preferences) -> Int {
        [preferences.weeklyLetterPush].filter { $0 }.count
    }
}
