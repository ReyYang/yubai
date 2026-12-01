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

    /// Reads an amount exactly as a row shows it: 「−42.00」 → 「支出 42 元」, 「+1,850.50」 → 「收入 1850.50 元」,
    /// no sign → 转账. Rows whose sign is relative (an account's own in / out) speak that same sign.
    /// Nil when the amount is hidden (「••••」) or not a money text.
    public static func amount(displayed text: String) -> String? {
        var body = Substring(text.trimmingCharacters(in: .whitespaces))
        let direction: Direction
        switch body.first {
        case "−", "-": direction = .expense; body = body.dropFirst()
        case "+": direction = .income; body = body.dropFirst()
        default: direction = .transfer
        }
        let digits = body.filter { $0 != "¥" && $0 != "," }
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        guard !digits.isEmpty, parts.count <= 2, parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let yuan = Int64(parts[0].isEmpty ? "0" : parts[0]) else { return nil }
        let fraction = parts.count == 2 ? String(parts[1].prefix(2)).padding(toLength: 2, withPad: "0", startingAt: 0) : "00"
        guard let fen = Int64(fraction) else { return nil }
        return amount(yuan * 100 + fen, direction)
    }

    /// The parts in reading order, joined by 「，」; empty parts and a part repeating the one before are left out.
    public static func label(_ parts: [String?]) -> String {
        var spoken: [String] = []
        for case let part? in parts where !part.isEmpty && part != spoken.last { spoken.append(part) }
        return spoken.joined(separator: "，")
    }
}
