import Foundation

public struct RepeatPreference: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var pinned: EntryHistory.Repeat?
    public var hidden: Bool?
    public var snapshot: EntryHistory.Repeat?
    public init(id: String, pinned: EntryHistory.Repeat? = nil, hidden: Bool? = nil, snapshot: EntryHistory.Repeat? = nil) {
        self.id = id; self.pinned = pinned; self.hidden = hidden == true ? true : nil; self.snapshot = snapshot
    }
    private enum CodingKeys: String, CodingKey { case id, pinned, hidden, snapshot }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        pinned = try c.decodeIfPresent(EntryHistory.Repeat.self, forKey: .pinned)
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) == true ? true : nil
        snapshot = try c.decodeIfPresent(EntryHistory.Repeat.self, forKey: .snapshot)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encodeIfPresent(pinned, forKey: .pinned)
        if hidden == true { try c.encode(true, forKey: .hidden) }
        try c.encodeIfPresent(snapshot, forKey: .snapshot)
    }
}
extension EntryHistory {
    /// An explicit frequent item is a template, not a transaction.
    public static func addRepeat(purpose: String, amount: Int64, category: String? = nil, subcategory: String? = nil,
                                 accountID: UUID? = nil, in ledger: inout Ledger, now: Date) throws {
        let clean = purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100, !clean.contains(where: { $0.isNewline }), (1...Money.limit).contains(amount) else {
            throw YubaiError.invalid("填写用途和有效金额。")
        }
        var next = ledger
        FirstUse.prepareForEntry(&next, now: now)
        let resolvedAccount = try resolveRepeatAccount(accountID, in: next)
        let (resolvedCategory, resolvedSub) = try resolveRepeatCategory(category, subcategory: subcategory, in: next)
        var preferences = next.repeatPreferences ?? []
        if let existingIndex = preferences.firstIndex(where: { row in
            guard row.hidden != true, let pinned = row.pinned else { return false }
            return pinned.purpose == clean && pinned.amount == amount && pinned.category == resolvedCategory
                && pinned.subcategory == resolvedSub && pinned.accountID == resolvedAccount.id
        }) {
            let row = preferences.remove(at: existingIndex)
            preferences.insert(row, at: 0)
            try save(preferences, in: &next); ledger = next
            return
        }
        let baseKey = "\(clean.utf8.count):\(clean):\(amount):\(resolvedCategory)"
        let usedIDs = Set(preferences.map(\.id))
        let id = usedIDs.contains(baseKey) ? UUID().uuidString : baseKey
        let value = Repeat(id: id, purpose: clean, amount: amount, category: resolvedCategory, subcategory: resolvedSub, accountID: resolvedAccount.id)
        preferences.insert(RepeatPreference(id: id, pinned: value), at: 0)
        try save(preferences, in: &next); ledger = next
    }
    /// Edit an existing manual「常用」item in place, keeping its stable identity and list position.
    public static func updateRepeat(id: String, purpose: String, amount: Int64, category: String, subcategory: String?,
                                    accountID: UUID, in ledger: inout Ledger) throws {
        let clean = purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100, !clean.contains(where: { $0.isNewline }), (1...Money.limit).contains(amount) else {
            throw YubaiError.invalid("填写用途和有效金额。")
        }
        var preferences = ledger.repeatPreferences ?? []
        guard let index = preferences.firstIndex(where: { $0.id == id && $0.pinned != nil && $0.hidden != true }) else {
            throw YubaiError.invalid("记录已移除。")
        }
        let resolvedAccount = try resolveRepeatAccount(accountID, in: ledger)
        let (resolvedCategory, resolvedSub) = try resolveRepeatCategory(category, subcategory: subcategory, in: ledger)
        preferences[index] = RepeatPreference(
            id: id,
            pinned: Repeat(id: id, purpose: clean, amount: amount, category: resolvedCategory, subcategory: resolvedSub, accountID: resolvedAccount.id)
        )
        try save(preferences, in: &ledger)
    }
    /// Permanently remove a manual「常用」item (no hidden graveyard; callers rely on ledger undo for 4s toast).
    public static func removeRepeat(id: String, in ledger: inout Ledger) throws {
        let preferences = (ledger.repeatPreferences ?? []).filter { $0.id != id }
        try save(preferences, in: &ledger)
    }
    private static func resolveRepeatAccount(_ accountID: UUID?, in ledger: Ledger) throws -> Account {
        if let accountID {
            guard let account = ledger.accounts.first(where: { $0.id == accountID && !$0.archived }) else {
                throw YubaiError.invalid("请选择账户。")
            }
            return account
        }
        guard let account = ManualBookkeeping.defaultAccount(in: ledger) else { throw YubaiError.invalid("请先添加账户。") }
        return account
    }
    private static func resolveRepeatCategory(_ category: String?, subcategory: String?, in ledger: Ledger) throws -> (String, String?) {
        let cleanCategory = category?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if cleanCategory.isEmpty || Classification.isPending(cleanCategory) {
            return (Classification.pendingCategory, nil)
        }
        guard ledger.selectableCategories.contains(where: { !$0.income && $0.name == cleanCategory }) else {
            throw YubaiError.invalid("分类已删除。")
        }
        let cleanSub = subcategory?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSub = (cleanSub?.isEmpty == false) ? cleanSub : nil
        if let resolvedSub,
           !SubcategoryClassifier.valid(CategoryAssignment(category: cleanCategory, subcategory: resolvedSub), in: ledger, nature: .expense) {
            throw YubaiError.invalid("这个小项不属于该主项。")
        }
        return (cleanCategory, resolvedSub)
    }
    public static func setPinned(_ repeatEntry: Repeat, pinned: Bool, in ledger: inout Ledger) throws {
        var preferences = ledger.repeatPreferences ?? []
        let index = preferences.firstIndex { $0.id == repeatEntry.id }
        var row = index.map { preferences[$0] } ?? RepeatPreference(id: repeatEntry.id)
        row.pinned = pinned ? repeatEntry : nil
        if pinned { row.hidden = nil; row.snapshot = nil }
        if let index { preferences[index] = row } else { preferences.insert(row, at: 0) }
        try save(preferences, in: &ledger)
    }
    public static func setHidden(_ repeatEntry: Repeat, hidden: Bool, in ledger: inout Ledger) throws {
        var preferences = ledger.repeatPreferences ?? []
        let index = preferences.firstIndex { $0.id == repeatEntry.id }
        var row = index.map { preferences[$0] } ?? RepeatPreference(id: repeatEntry.id)
        row.hidden = hidden ? true : nil
        if hidden { row.pinned = nil; row.snapshot = repeatEntry }
        else {
            var restored = row.snapshot ?? repeatEntry
            // Hidden snapshots retain historical accounts; visible rows need a usable account again.
            if !ledger.accounts.contains(where: { $0.id == restored.accountID && !$0.archived }) {
                guard let account = ManualBookkeeping.defaultAccount(in: ledger) else { throw YubaiError.invalid("请先添加账户。") }
                restored.accountID = account.id
            }
            row.pinned = restored; row.snapshot = nil
        }
        if let index { preferences[index] = row } else { preferences.append(row) }
        try save(preferences, in: &ledger)
    }
    public static func unhide(_ id: String, in ledger: inout Ledger, now: Date) throws {
        guard let row = hiddenRepeats(in: ledger, now: now).first(where: { $0.id == id }) else { return }
        if let entry = row.entry { try setHidden(entry, hidden: false, in: &ledger) }
        else { try save((ledger.repeatPreferences ?? []).filter { $0.id != id }, in: &ledger) }
    }
    /// Ordered rows are pinned too, so maintenance survives the rolling 30-day window.
    public static func reorder(_ repeats: [Repeat], in ledger: inout Ledger) throws {
        guard Set(repeats.map(\.id)).count == repeats.count else { throw YubaiError.invalid("记录信息无效。") }
        let ids = Set(repeats.map(\.id))
        let preferences = repeats.map { RepeatPreference(id: $0.id, pinned: $0) } + (ledger.repeatPreferences ?? []).filter { !ids.contains($0.id) }
        try save(preferences, in: &ledger)
    }
    private static func save(_ preferences: [RepeatPreference], in ledger: inout Ledger) throws {
        var next = ledger
        let rows = preferences.filter { $0.pinned != nil || $0.hidden == true }
        next.repeatPreferences = rows.isEmpty ? nil : rows
        try next.validate(); ledger = next
    }
    static func validateRepeatPreferences(in ledger: Ledger) throws {
        let rows = ledger.repeatPreferences ?? []
        func valid(_ entry: Repeat, id: String, requiresAccount: Bool) -> Bool {
            id == entry.id && !entry.purpose.isEmpty && entry.purpose.count <= 4000 &&
                (1...Money.limit).contains(entry.amount) && (!requiresAccount || ledger.accounts.contains { $0.id == entry.accountID })
        }
        guard rows.count <= 1000, Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy({ row in
                  guard !row.id.isEmpty, row.id.count <= 5000 else { return false }
                  return (row.pinned.map { valid($0, id: row.id, requiresAccount: true) } ?? true) &&
                      (row.snapshot.map { valid($0, id: row.id, requiresAccount: row.hidden != true) } ?? true)
              }) else { throw YubaiError.invalid("记录信息无效。") }
    }
}
