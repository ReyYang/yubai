import Foundation

/// Suggestions use recorded choices only. Text is an equality key, never a keyword classifier.
public enum EntryHistory {
    public struct Recall: Identifiable, Equatable, Sendable {
        public var id: String { purpose }
        public let purpose: String
        public let entry: Entry
        public let count: Int
    }
    public static func recentPurposes(in ledger: Ledger, nature: Nature, now: Date = Dates.now, limit: Int = 6) -> [Recall] {
        let rows = ledger.entries.filter { $0.deletedAt == nil && $0.nature == nature && $0.date <= now }
        let names = Set(ledger.categories.flatMap { [$0.name] + $0.subcategories } + [Classification.pendingCategory, "没分类"])
        let groups = Dictionary(grouping: rows.filter { !purpose($0).isEmpty && !names.contains(purpose($0)) }, by: purpose)
        return groups.map { key, rows in
            Recall(purpose: key, entry: rows.max(by: older)!, count: rows.count)
        }.sorted {
            // A recent single use can outrank a much older repeated use.
            let a = score($0, now: now); let b = score($1, now: now)
            if a != b { return a > b }
            if $0.entry.date != $1.entry.date { return $0.entry.date > $1.entry.date }
            return $0.purpose < $1.purpose
        }.prefix(max(0, limit)).map { $0 }
    }
    public static func suggestion(purpose text: String, nature: Nature, in ledger: Ledger, at now: Date = Dates.now,
                                  calendar: Calendar = Dates.calendar) -> CategoryAssignment? {
        guard nature != .transfer else { return nil }
        let rows = ledger.entries.filter { $0.deletedAt == nil && $0.nature == nature && $0.date <= now }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func assignment(_ entry: Entry) -> CategoryAssignment? {
            let value = ledger.normalizedCategory(for: entry)
            guard ledger.selectableCategories.contains(where: { $0.name == value.category && $0.income == (nature != .refund && nature.inflow) }) else { return nil }
            return value
        }
        // The last matching entry is authoritative, including an unsorted choice.
        if !clean.isEmpty, let last = rows.filter({ purpose($0) == clean }).max(by: older) { return assignment(last) }
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let window = rows.filter {
            let value = calendar.component(.hour, from: $0.date) * 60 + calendar.component(.minute, from: $0.date)
            let distance = abs(value - minute)
            return min(distance, 1440 - distance) <= 120
        }.filter { assignment($0) != nil }
        let groups = Dictionary(grouping: window, by: { assignment($0)!.category })
        let winner = groups.sorted {
            if $0.value.count != $1.value.count { return $0.value.count > $1.value.count }
            let a = $0.value.max(by: older)!; let b = $1.value.max(by: older)!
            if a.date != b.date { return a.date > b.date }
            return $0.key < $1.key
        }.first
        return winner.map { CategoryAssignment(category: $0.key) }
    }
    private static func purpose(_ entry: Entry) -> String { (entry.purpose ?? entry.title).trimmingCharacters(in: .whitespacesAndNewlines) }
    private static func older(_ a: Entry, _ b: Entry) -> Bool {
        if a.date != b.date { return a.date < b.date }
        if a.recordedAt != b.recordedAt { return (a.recordedAt ?? a.date) < (b.recordedAt ?? b.date) }
        return a.id.uuidString < b.id.uuidString
    }
    private static func score(_ recall: Recall, now: Date) -> Double {
        Double(recall.count) / (1 + max(0, now.timeIntervalSince(recall.entry.date)) / (30 * 86_400))
    }
}

public enum RecentlyDeleted {
    public static func cutoff(now: Date = Dates.now, calendar: Calendar = Dates.calendar) -> Date {
        calendar.date(byAdding: .day, value: -30, to: now)!
    }
    /// Merged transfer evidence is not a deletion: it keeps the import's
    /// fingerprints and only leaves with its kept record or that batch's undo.
    static func isMergeEvidence(_ entry: Entry, kept: Set<UUID>) -> Bool {
        entry.mergedIntoID.map(kept.contains) ?? false
    }
    public static func entries(in ledger: Ledger, now: Date = Dates.now, calendar: Calendar = Dates.calendar) -> [Entry] {
        let cutoff = cutoff(now: now, calendar: calendar)
        let kept = Set(ledger.entries.map(\.id))
        return ledger.entries.filter { entry in entry.deletedAt.map { $0 > cutoff } ?? false && !isMergeEvidence(entry, kept: kept) }.sorted {
            if $0.deletedAt != $1.deletedAt { return $0.deletedAt! > $1.deletedAt! }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
    public static func daysRemaining(_ entry: Entry, now: Date = Dates.now, calendar: Calendar = Dates.calendar) -> Int {
        guard let deleted = entry.deletedAt, let end = calendar.date(byAdding: .day, value: 30, to: deleted) else { return 0 }
        return max(0, Int(ceil(end.timeIntervalSince(now) / 86_400)))
    }
    public static func restore(_ id: UUID, in ledger: inout Ledger, now: Date = Dates.now, calendar: Calendar = Dates.calendar) throws {
        guard let index = ledger.entries.firstIndex(where: { $0.id == id }),
              let deleted = ledger.entries[index].deletedAt, deleted > cutoff(now: now, calendar: calendar) else {
            throw YubaiError.invalid("这笔已清掉")
        }
        let kept = Set(ledger.entries.map(\.id))
        guard !isMergeEvidence(ledger.entries[index], kept: kept) else { throw YubaiError.invalid("这笔已并入一笔转账") }
        try FixedFlows.checkRestorable([id], in: ledger)
        ledger.entries[index].deletedAt = nil; ledger.entries[index].mergedIntoID = nil
        Reconciliation.syncAnchor(with: ledger.entries[index], restoring: true, in: &ledger)
    }
    @discardableResult public static func purge(in ledger: inout Ledger, now: Date = Dates.now, calendar: Calendar = Dates.calendar) -> Int {
        let cutoff = cutoff(now: now, calendar: calendar); let count = ledger.entries.count
        // Evidence lives exactly as long as its kept record, whatever its own date,
        // so it never reappears on its own.
        let kept = Set(ledger.entries.lazy.filter { $0.mergedIntoID == nil && $0.deletedAt.map { $0 > cutoff } ?? true }.map(\.id))
        func purged(_ entry: Entry) -> Bool {
            guard let deleted = entry.deletedAt else { return false }
            return entry.mergedIntoID != nil ? !isMergeEvidence(entry, kept: kept) : deleted <= cutoff
        }
        let gone = ledger.entries.filter { $0.mergedIntoID == nil && $0.planID != nil && purged($0) }
        ledger.entries.removeAll(where: purged)
        FixedFlows.skipPurgedPayments(gone, in: &ledger)
        return count - ledger.entries.count
    }
    public static func clear(in ledger: inout Ledger) {
        let kept = Set(ledger.entries.lazy.filter { $0.deletedAt == nil }.map(\.id))
        let gone = ledger.entries.filter { $0.deletedAt != nil && $0.mergedIntoID == nil && $0.planID != nil && !isMergeEvidence($0, kept: kept) }
        ledger.entries.removeAll { $0.deletedAt != nil && !isMergeEvidence($0, kept: kept) }
        FixedFlows.skipPurgedPayments(gone, in: &ledger)
    }
}

extension EntryHistory {
    public static func categoryHint(purpose text: String, nature: Nature, in ledger: Ledger, now: Date) -> CategoryAssignment? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, nature != .transfer else { return nil }
        let rows = Array(ledger.entries.filter { $0.deletedAt == nil && $0.nature == nature && $0.date <= now && purpose($0) == clean }
            .sorted { older($1, $0) }.prefix(3))
        guard rows.count >= 2 else { return nil }
        let assignments = rows.map { ledger.normalizedCategory(for: $0) }
        guard let main = assignments.first(where: { choice in assignments.filter { $0.category == choice.category }.count >= 2 }) else { return nil }
        let sub = assignments.first { choice in choice.category == main.category && assignments.filter { $0 == choice }.count >= 2 }?.subcategory
        let winner = CategoryAssignment(category: main.category, subcategory: sub)
        guard ledger.selectableCategories.contains(where: { $0.name == winner.category && $0.income == nature.categoryIncome }) else { return nil }
        return winner
    }
    public static func recalls(matching text: String, nature: Nature, in ledger: Ledger, now: Date, limit: Int = 4) -> [Recall] {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return Array(recentPurposes(in: ledger, nature: nature, now: now, limit: ledger.entries.count)
            .filter { clean.isEmpty || $0.purpose.range(of: clean, options: .caseInsensitive) != nil }.prefix(max(0, limit)))
    }
    public struct Repeat: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var nature: Nature
        public var purpose: String
        public var amount: Int64
        public var category: String
        public var subcategory: String?
        public var accountID: UUID
        public var otherAccountID: UUID?
        public var savingsSide: SavingsSide?

        public init(id: String, nature: Nature = .expense, purpose: String, amount: Int64, category: String,
                    subcategory: String? = nil, accountID: UUID, otherAccountID: UUID? = nil, savingsSide: SavingsSide? = nil) {
            self.id = id
            self.nature = nature
            self.purpose = purpose
            self.amount = amount
            self.category = category
            self.subcategory = subcategory
            self.accountID = accountID
            self.otherAccountID = otherAccountID
            self.savingsSide = savingsSide
        }

        private enum CodingKeys: String, CodingKey {
            case id, nature, purpose, amount, category, subcategory, accountID, otherAccountID, savingsSide
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            nature = try c.decodeIfPresent(Nature.self, forKey: .nature) ?? .expense
            purpose = try c.decode(String.self, forKey: .purpose)
            amount = try c.decode(Int64.self, forKey: .amount)
            category = try c.decode(String.self, forKey: .category)
            subcategory = try c.decodeIfPresent(String.self, forKey: .subcategory)
            accountID = try c.decode(UUID.self, forKey: .accountID)
            otherAccountID = try c.decodeIfPresent(UUID.self, forKey: .otherAccountID)
            savingsSide = try c.decodeIfPresent(SavingsSide.self, forKey: .savingsSide)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            if nature != .expense { try c.encode(nature, forKey: .nature) }
            try c.encode(purpose, forKey: .purpose)
            try c.encode(amount, forKey: .amount)
            try c.encode(category, forKey: .category)
            try c.encodeIfPresent(subcategory, forKey: .subcategory)
            try c.encode(accountID, forKey: .accountID)
            try c.encodeIfPresent(otherAccountID, forKey: .otherAccountID)
            try c.encodeIfPresent(savingsSide, forKey: .savingsSide)
        }
    }
    public struct HiddenRepeat: Equatable, Sendable, Identifiable {
        public let id: String
        public let entry: Repeat?
        public let purpose: String?
        public let amount: Int64?
        init(id: String, entry: Repeat?) {
            self.id = id; self.entry = entry
            let legacy = entry == nil ? Self.legacyDisplayData(id) : nil
            purpose = entry?.purpose ?? legacy?.purpose; amount = entry?.amount ?? legacy?.amount
        }
        private static func legacyDisplayData(_ id: String) -> (purpose: String, amount: Int64)? {
            // The name length counts UTF-8 bytes, and the name itself may contain colons.
            let bytes = Array(id.utf8)
            guard let separator = bytes.firstIndex(of: 58),
                  let count = Int(String(decoding: bytes[..<separator], as: UTF8.self)),
                  count > 0, count < bytes.count - separator - 1 else { return nil }
            let start = separator + 1, end = start + count
            guard bytes[end] == 58, let purpose = String(bytes: bytes[start..<end], encoding: .utf8) else { return nil }
            let tail = String(decoding: bytes[(end + 1)...], as: UTF8.self).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard tail.count == 2, !tail[1].isEmpty, let amount = Int64(tail[0]), (1...Money.limit).contains(amount) else { return nil }
            return (purpose, amount)
        }
    }
    public static func hiddenRepeats(in ledger: Ledger, now: Date) -> [HiddenRepeat] {
        let automatic = Dictionary(uniqueKeysWithValues: automaticRepeats(in: ledger, now: now).map { ($0.id, $0) })
        return (ledger.repeatPreferences ?? []).filter { $0.hidden == true }.map {
            HiddenRepeat(id: $0.id, entry: $0.snapshot ?? automatic[$0.id])
        }
    }
    public static func repeats(in ledger: Ledger, now: Date, limit: Int = 3) -> [Repeat] {
        guard limit > 0 else { return [] }
        let preferences = ledger.repeatPreferences ?? []
        let manual = preferences.filter { $0.hidden != true }.compactMap(\.pinned)
        return Array(manual.prefix(limit))
    }
    static func repeatDedupKey(_ item: Repeat) -> String {
        switch item.nature {
        case .expense:
            "\(item.purpose.utf8.count):\(item.purpose):\(item.amount):\(item.category)"
        case .income:
            "income:\(item.purpose.utf8.count):\(item.purpose):\(item.amount):\(item.category)"
        default:
            "transfer:\(item.purpose.utf8.count):\(item.purpose):\(item.amount):\(item.accountID.uuidString):\(item.otherAccountID?.uuidString ?? "")"
        }
    }
    /// 30-day hand-recorded frequent expense / income / transfer suggestions for the「新建常用」one-tap chips,
    /// excluding items already present in the user's manual「常用」list.
    public static func suggestedRepeats(in ledger: Ledger, now: Date, limit: Int = 6) -> [Repeat] {
        guard limit > 0 else { return [] }
        let manual = repeats(in: ledger, now: now, limit: 1000)
        let manualIDs = Set(manual.map(\.id))
        let manualKeys = Set(manual.map(repeatDedupKey))
        return Array(automaticRepeats(in: ledger, now: now).filter { candidate in
            !manualIDs.contains(candidate.id) && !manualKeys.contains(repeatDedupKey(candidate))
        }.prefix(limit))
    }
    private static func repeatNature(for entry: Entry) -> Nature? {
        switch entry.nature {
        case .expense: return .expense
        case .income: return .income
        case .transfer, .repayment, .investBuy, .investSell:
            guard let other = entry.otherAccountID, other != entry.accountID else { return nil }
            return .transfer
        default: return nil
        }
    }
    private static func automaticRepeats(in ledger: Ledger, now: Date) -> [Repeat] {
        let from = Dates.addDays(-30, to: now)
        let rows = ledger.entries.filter {
            $0.deletedAt == nil && repeatNature(for: $0) != nil && $0.recordedAt != nil && $0.batchID == nil
                && $0.date >= from && $0.date <= now && $0.planID == nil && $0.rentID == nil
                && !purpose($0).isEmpty && (1...Money.limit).contains($0.amount)
        }
        func key(_ entry: Entry) -> String {
            let name = purpose(entry)
            let nature = repeatNature(for: entry) ?? .expense
            switch nature {
            case .expense:
                let category = ledger.normalizedCategory(for: entry).category
                return "\(name.utf8.count):\(name):\(entry.amount):\(category)"
            case .income:
                let category = ledger.normalizedCategory(for: entry).category
                return "income:\(name.utf8.count):\(name):\(entry.amount):\(category)"
            default:
                let route = entry.directionalRoute
                return "transfer:\(name.utf8.count):\(name):\(entry.amount):\(route.from.uuidString):\(route.to?.uuidString ?? "")"
            }
        }
        return Dictionary(grouping: rows, by: key).filter { $0.value.count >= 2 }.sorted {
            let a = $0.value.max(by: older)!, b = $1.value.max(by: older)!
            let aScore = Double($0.value.count) / max(1, now.timeIntervalSince(a.date) / 86_400)
            let bScore = Double($1.value.count) / max(1, now.timeIntervalSince(b.date) / 86_400)
            return aScore == bScore ? $0.key < $1.key : aScore > bScore
        }.map { id, rows in
            let entry = rows.max(by: older)!
            let nature = repeatNature(for: entry) ?? .expense
            if nature == .transfer {
                let side: SavingsSide? = entry.savingsSide
                    ?? (entry.fromReserve ? .savings : (entry.intoFixedSavings ? .savings : nil))
                // 常用 transfers are 从 → 到: a 赎回 starts at the investment, not at the cash it lands in.
                let route = entry.directionalRoute
                return Repeat(id: id, nature: .transfer, purpose: purpose(entry), amount: entry.amount,
                              category: "内部移动", subcategory: nil, accountID: route.from,
                              otherAccountID: route.to, savingsSide: side)
            }
            let assignment = ledger.normalizedCategory(for: entry)
            return Repeat(id: id, nature: nature, purpose: purpose(entry), amount: entry.amount,
                          category: assignment.category, subcategory: assignment.subcategory, accountID: entry.accountID)
        }
    }
}
