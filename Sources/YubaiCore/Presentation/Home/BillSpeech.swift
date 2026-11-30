import Foundation

/// What VoiceOver reads for a bill row: 「午饭，餐饮，招行储蓄卡，支出 32 元，今天」.
/// Amounts read as a direction and yuan, never as a signed decimal ("minus 32 point 00").
public enum BillSpeech {
    public enum Direction: Equatable, Sendable { case expense, income, transfer }

    /// A paired move reads 转账; otherwise money in reads 收入 (also when saved straight away: the 存入 tag says where), out reads 支出.
    public static func direction(of entry: Entry) -> Direction {
        if entry.nature.paired { return .transfer }
        return entry.nature.inflow ? .income : .expense
    }

    /// 「支出 32 元」, 「收入 32.50 元」: whole yuan drop the cents.
    public static func amount(_ cents: Int64, _ direction: Direction) -> String {
        let value = cents.magnitude
        let yuan = value / 100, fen = value % 100
        let number = fen == 0 ? String(yuan) : String(yuan) + "." + (fen < 10 ? "0" : "") + String(fen)
        let word = switch direction {
        case .expense: "支出"
        case .income: "收入"
        case .transfer: "转账"
        }
        return word + " " + number + " 元"
    }

    /// The parts in reading order, joined by 「，」; empty parts and a part repeating the one before are left out.
    public static func label(_ parts: [String?]) -> String {
        var spoken: [String] = []
        for case let part? in parts where !part.isEmpty && part != spoken.last { spoken.append(part) }
        return spoken.joined(separator: "，")
    }
}
