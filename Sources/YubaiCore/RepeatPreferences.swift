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
    private static let allowedRepeatNatures: Set<Nature> = [.expense, .income, .transfer]

    /// Whether a pair of accounts represents an investment buy/redeem route that carries `savingsSide`.
    public static func repeatSupportsSavingsSide(from source: Account, to destination: Account) -> Bool {
        (source.holdsCash && destination.kind == .investment) || (source.kind == .investment && destination.holdsCash)
    }

    /// An explicit frequent item is a template, not a transaction. Supports expense, income, and transfer (1A).
    public static func addRepeat(purpose: String, amount: Int64, nature: Nature = .expense, category: String? = nil,
                                 subcategory: String? = nil, accountID: UUID? = nil, otherAccountID: UUID? = nil,
                                 savingsSide: SavingsSide? = nil, in ledger: inout Ledger, now: Date) throws {
        guard allowedRepeatNatures.contains(nature) else { throw YubaiError.invalid("不支持的常用类型。") }
        let clean = purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100, !clean.contains(where: { $0.isNewline }), (1...Money.limit).contains(amount) else {
            throw YubaiError.invalid("填写用途和有效金额。")
        }
        var next = ledger
        FirstUse.prepareForEntry(&next, now: now)
        let resolvedAccount = try resolveRepeatAccount(accountID, nature: nature, in: next)
        let resolvedOther: Account?
        let resolvedCategory: String
        let resolvedSub: String?
        let resolvedSide: SavingsSide?
        if nature == .transfer {
            guard let otherAccountID, otherAccountID != resolvedAccount.id else {
                throw YubaiError.invalid("转账的两个账户必须不同。")
            }
            let dest = try resolveRepeatAccount(otherAccountID, nature: .transfer, in: next)
            resolvedOther = dest
            resolvedCategory = "内部移动"
            resolvedSub = nil
            resolvedSide = repeatSupportsSavingsSide(from: resolvedAccount, to: dest) ? (savingsSide ?? .spendable) : nil
        } else {
            resolvedOther = nil
            let pair = try resolveRepeatCategory(category, subcategory: subcategory, income: nature == .income, in: next)
            resolvedCategory = pair.0
            resolvedSub = pair.1
            resolvedSide = nil
        }
        var preferences = next.repeatPreferences ?? []
        if let existingIndex = preferences.firstIndex(where: { row in
            guard row.hidden != true, let pinned = row.pinned else { return false }
            return pinned.nature == nature && pinned.purpose == clean && pinned.amount == amount
                && pinned.category == resolvedCategory && pinned.subcategory == resolvedSub
                && pinned.accountID == resolvedAccount.id && pinned.otherAccountID == resolvedOther?.id
                && pinned.savingsSide == resolvedSide
        }) {
            let row = preferences.remove(at: existingIndex)
            preferences.insert(row, at: 0)
            try save(preferences, in: &next); ledger = next
            return
        }
        let temp = Repeat(id: "", nature: nature, purpose: clean, amount: amount, category: resolvedCategory,
                          subcategory: resolvedSub, accountID: resolvedAccount.id, otherAccountID: resolvedOther?.id,
                          savingsSide: resolvedSide)
        let baseKey = repeatDedupKey(temp)
        let usedIDs = Set(preferences.map(\.id))
        let id = usedIDs.contains(baseKey) ? UUID().uuidString : baseKey
        let value = Repeat(id: id, nature: nature, purpose: clean, amount: amount, category: resolvedCategory,
                           subcategory: resolvedSub, accountID: resolvedAccount.id, otherAccountID: resolvedOther?.id,
                           savingsSide: resolvedSide)
        preferences.insert(RepeatPreference(id: id, pinned: value), at: 0)
        try save(preferences, in: &next); ledger = next
    }
    /// Edit an existing manual「常用」item in place, keeping its stable identity and list position.
    public static func updateRepeat(id: String, purpose: String, amount: Int64, nature: Nature = .expense,
                                    category: String, subcategory: String?, accountID: UUID,
                                    otherAccountID: UUID? = nil, savingsSide: SavingsSide? = nil,
                                    in ledger: inout Ledger) throws {
        guard allowedRepeatNatures.contains(nature) else { throw YubaiError.invalid("不支持的常用类型。") }
        let clean = purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100, !clean.contains(where: { $0.isNewline }), (1...Money.limit).contains(amount) else {
            throw YubaiError.invalid("填写用途和有效金额。")
        }
        var preferences = ledger.repeatPreferences ?? []
        guard let index = preferences.firstIndex(where: { $0.id == id && $0.pinned != nil && $0.hidden != true }) else {
            throw YubaiError.invalid("记录已移除。")
        }
        let resolvedAccount = try resolveRepeatAccount(accountID, nature: nature, in: ledger)
        let resolvedOther: Account?
        let resolvedCategory: String
        let resolvedSub: String?
        let resolvedSide: SavingsSide?
        if nature == .transfer {
            guard let otherAccountID, otherAccountID != resolvedAccount.id else {
                throw YubaiError.invalid("转账的两个账户必须不同。")
            }
            let dest = try resolveRepeatAccount(otherAccountID, nature: .transfer, in: ledger)
            resolvedOther = dest
            resolvedCategory = "内部移动"
            resolvedSub = nil
            resolvedSide = repeatSupportsSavingsSide(from: resolvedAccount, to: dest) ? (savingsSide ?? .spendable) : nil
        } else {
            resolvedOther = nil
            let pair = try resolveRepeatCategory(category, subcategory: subcategory, income: nature == .income, in: ledger)
            resolvedCategory = pair.0
            resolvedSub = pair.1
            resolvedSide = nil
        }
        preferences[index] = RepeatPreference(
            id: id,
            pinned: Repeat(id: id, nature: nature, purpose: clean, amount: amount, category: resolvedCategory,
                           subcategory: resolvedSub, accountID: resolvedAccount.id, otherAccountID: resolvedOther?.id,
                           savingsSide: resolvedSide)
        )
        try save(preferences, in: &ledger)
    }
    /// Permanently remove a manual「常用」item (no hidden graveyard; callers rely on ledger undo for 4s toast).
    public static func removeRepeat(id: String, in ledger: inout Ledger) throws {
        let preferences = (ledger.repeatPreferences ?? []).filter { $0.id != id }
        try save(preferences, in: &ledger)
    }
    /// Builds the 1-tap recording ChangeSet for a「常用」item across expense, income, and transfer (YHU-11 1A).
    public static func repeatChange(_ entry: Repeat, in ledger: Ledger, now: Date = Dates.now) throws -> ChangeSet {
        guard (1...Money.limit).contains(entry.amount) else { throw YubaiError.invalid("请核对金额。") }
        switch entry.nature {
        case .expense:
            guard let account = ledger.accounts.first(where: { $0.id == entry.accountID && !$0.archived })
                    ?? ManualBookkeeping.defaultAccount(in: ledger, nature: .expense) else {
                throw YubaiError.invalid("请先添加账户。")
            }
            let input = EntrySaveInput(type: .expense, amountCents: entry.amount, purpose: entry.purpose,
                                       category: entry.category, subcategory: entry.subcategory,
                                       accountID: account.id, date: now)
            return try EntrySaveMapper.makeChange(input, in: ledger, now: now)
        case .income:
            guard let account = ledger.accounts.first(where: { $0.id == entry.accountID && !$0.archived })
                    ?? ManualBookkeeping.defaultAccount(in: ledger, nature: .income) else {
                throw YubaiError.invalid("请先添加账户。")
            }
            let input = EntrySaveInput(type: .income, amountCents: entry.amount, purpose: entry.purpose,
                                       category: entry.category, subcategory: entry.subcategory,
                                       accountID: account.id, date: now)
            return try EntrySaveMapper.makeChange(input, in: ledger, now: now)
        case .transfer:
            guard let source = ledger.accounts.first(where: { $0.id == entry.accountID && !$0.archived }),
                  let destID = entry.otherAccountID,
                  let destination = ledger.accounts.first(where: { $0.id == destID && !$0.archived }),
                  source.id != destination.id else {
                throw YubaiError.invalid("请核对转账的两个账户。")
            }
            let isInvestBuy = source.holdsCash && destination.kind == .investment
            let isInvestSell = source.kind == .investment && destination.holdsCash
            let side: SavingsSide? = (isInvestBuy || isInvestSell) ? (entry.savingsSide ?? .spendable) : nil
            let savesAsDeposit = (source.kind == .cash || source.kind == .bank) && destination.kind == .investment
            let input = EntrySaveInput(type: savesAsDeposit ? .deposit : .transfer, amountCents: entry.amount,
                                       purpose: entry.purpose, category: "内部移动", subcategory: nil,
                                       accountID: source.id, destinationAccountID: destination.id, date: now,
                                       exception: (isInvestBuy && side == .savings) ? .reserve : nil,
                                       keepInFixedSavings: isInvestSell && side == .savings,
                                       savingsSide: side)
            return try EntrySaveMapper.makeChange(input, in: ledger, now: now)
        default:
            throw YubaiError.invalid("不支持的常用类型。")
        }
    }
    private static func resolveRepeatAccount(_ accountID: UUID?, nature: Nature = .expense, in ledger: Ledger) throws -> Account {
        if let accountID {
            guard let account = ledger.accounts.first(where: { $0.id == accountID && !$0.archived }) else {
                throw YubaiError.invalid("请选择账户。")
            }
            return account
        }
        guard let account = ManualBookkeeping.defaultAccount(in: ledger, nature: nature) else { throw YubaiError.invalid("请先添加账户。") }
        return account
    }
    private static func resolveRepeatCategory(_ category: String?, subcategory: String?, income: Bool, in ledger: Ledger) throws -> (String, String?) {
        let cleanCategory = category?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if cleanCategory.isEmpty || Classification.isPending(cleanCategory) {
            return (Classification.pendingCategory, nil)
        }
        guard ledger.selectableCategories.contains(where: { $0.income == income && $0.name == cleanCategory }) else {
            throw YubaiError.invalid("分类已删除。")
        }
        let cleanSub = subcategory?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSub = (cleanSub?.isEmpty == false) ? cleanSub : nil
        if let resolvedSub,
           !SubcategoryClassifier.valid(CategoryAssignment(category: cleanCategory, subcategory: resolvedSub), in: ledger, nature: income ? .income : .expense) {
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
                guard let account = ManualBookkeeping.defaultAccount(in: ledger, nature: restored.nature) else { throw YubaiError.invalid("请先添加账户。") }
                restored.accountID = account.id
            }
            if restored.nature == .transfer,
               let otherID = restored.otherAccountID,
               !ledger.accounts.contains(where: { $0.id == otherID && !$0.archived }) {
                guard let fallback = ledger.accounts.first(where: { !$0.archived && $0.id != restored.accountID }) else {
                    throw YubaiError.invalid("请先添加账户。")
                }
                restored.otherAccountID = fallback.id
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
            guard id == entry.id, allowedRepeatNatures.contains(entry.nature),
                  !entry.purpose.isEmpty, entry.purpose.count <= 4000,
                  (1...Money.limit).contains(entry.amount),
                  (!requiresAccount || ledger.accounts.contains { $0.id == entry.accountID }) else { return false }
            if entry.nature == .transfer {
                guard let otherID = entry.otherAccountID, otherID != entry.accountID else { return false }
                return !requiresAccount || ledger.accounts.contains { $0.id == otherID }
            }
            return true
        }
        guard rows.count <= 1000, Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy({ row in
                  guard !row.id.isEmpty, row.id.count <= 5000 else { return false }
                  return (row.pinned.map { valid($0, id: row.id, requiresAccount: true) } ?? true) &&
                      (row.snapshot.map { valid($0, id: row.id, requiresAccount: row.hidden != true) } ?? true)
              }) else { throw YubaiError.invalid("记录信息无效。") }
    }
}
