import Foundation

public struct QuickCapturePreferences: Codable, Equatable, Sendable {
    public var cardAccounts: [String: UUID] = [:]
    // Decode-only legacy payload, consumed and cleared by Ledger.init(from:).
    var merchantCategories: [String: String] = [:]
    public init() {}
    private enum CodingKeys: String, CodingKey { case cardAccounts, merchantCategories }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cardAccounts = try c.decodeIfPresent([String: UUID].self, forKey: .cardAccounts) ?? [:]
        merchantCategories = try c.decodeIfPresent([String: String].self, forKey: .merchantCategories) ?? [:]
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(cardAccounts, forKey: .cardAccounts)
    }
}
public struct QuickCaptureOrigin: Codable, Equatable, Sendable {
    public var merchant: String?; public var card: String?; public var transactionDate: Date?; public var withoutOpeningApp: Bool
    public init(merchant: String? = nil, card: String? = nil, transactionDate: Date? = nil, withoutOpeningApp: Bool) {
        self.merchant = merchant; self.card = card; self.transactionDate = transactionDate; self.withoutOpeningApp = withoutOpeningApp
    }
}
public enum QuickCaptureResult: Equatable, Sendable {
    case needsFollowUp
    case drafts([EntryDraft])
}
/// Where the app and widget extension share the quick-capture snapshot. The App Group comes from the
/// host's Info.plist, which the build fills only when `YUBAI_APP_GROUP = YES`; any other value means
/// App Groups are off, so neither side may touch a shared container.
public enum QuickCaptureSharing {
    public static let infoKey = "YubaiAppGroupIdentifier"
    public static let snapshotFileName = "quick-capture.json"
    public static func appGroupIdentifier(infoValue: Any?) -> String? {
        guard let value = (infoValue as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.hasPrefix("group."), !value.contains("$(") else { return nil }
        return value
    }
}
public struct QuickCaptureSnapshot: Codable, Equatable, Sendable {
    public struct Frequent: Codable, Equatable, Sendable {
        public var purpose: String; public var amount: Int64; public var category: String
    }
    public var headlineTitle: String?
    public var generatedAt: Date; public var available: Int64; public var todayCount: Int; public var todayTotal: Int64
    public var frequent: [Frequent]
    public init(ledger: Ledger, now: Date = Dates.now) {
        let value = Finance.spendableBreakdown(ledger, now: now)
        generatedAt = now; available = value.headlineAmount; headlineTitle = value.headlineTitle
        let entries = ledger.activeEntries.filter { $0.date <= now }
        let today = entries.filter { Dates.calendar.isDate($0.date, inSameDayAs: now) }
        todayCount = today.count
        // Spending less income, like 首页's day net turned round: moves between own accounts and 调整 are neither (YHU-34).
        todayTotal = -HomeBillList.net(today)
        // 同一用途、金额和分类算一项；频次相同时优先最近记过的。
        let groups = Dictionary(grouping: entries.filter { $0.nature == .expense }) {
            FrequentKey(purpose: $0.displayTitle, amount: $0.amount, category: $0.category)
        }
        frequent = groups.keys.sorted {
            let a = groups[$0]!, b = groups[$1]!
            if a.count != b.count { return a.count > b.count }
            let ad = a.map(\.date).max()!, bd = b.map(\.date).max()!
            if ad != bd { return ad > bd }
            return $0.purpose + $0.category + String($0.amount) < $1.purpose + $1.category + String($1.amount)
        }.prefix(3).map { Frequent(purpose: $0.purpose, amount: $0.amount, category: $0.category) }
    }
    private struct FrequentKey: Hashable { var purpose: String; var amount: Int64; var category: String }
}

public enum QuickCapture {
    public static func parse(_ text: String, in ledger: Ledger, now: Date = Dates.now) throws -> QuickCaptureResult {
        let amounts = EntryAmountParser.entries(in: text)
        guard !amounts.isEmpty else { return .needsFollowUp }
        guard let account = ManualBookkeeping.defaultAccount(in: ledger) else { throw YubaiError.invalid("请先添加账户。") }
        return .drafts(amounts.map { item in
            var purpose = item.text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            // 金额解析仍只使用 EntryAmountParser；这里仅清理连接词。
            while let first = purpose.first, "和与及".contains(first) { purpose.removeFirst(); purpose = purpose.trimmingCharacters(in: .whitespaces) }
            // 「还信用卡 2000」「还花呗 300」 move money to the card; they are not spending and teach no category.
            if let card = ManualBookkeeping.repaymentTarget(for: purpose, in: ledger),
               let cash = ManualBookkeeping.defaultAccount(in: ledger, nature: .income), cash.holdsCash {
                var draft = EntryDraft(date: now, amount: item.amount, amountConfirmed: true, nature: .repayment, accountID: cash.id,
                                       title: purpose, category: "内部移动", purpose: purpose)
                draft.otherAccountID = card.id
                return draft
            }
            let choice = CategoryGuesser.guess(purpose, nature: .expense, date: now, in: ledger)
            let category = choice?.category ?? Classification.pendingCategory
            return EntryDraft(date: now, amount: item.amount, amountConfirmed: true, accountID: account.id,
                              title: purpose.isEmpty ? Classification.displayCategory(category) : purpose, category: category, subcategory: choice?.subcategory, purpose: purpose.isEmpty ? nil : purpose)
        })
    }
    public static func available(in ledger: Ledger, now: Date = Dates.now) -> Int64 { Finance.funds(ledger, now: now).available }
    public enum Entrance: String, CaseIterable, Sendable { case applePay = "Apple Pay", siri = "Siri／快捷指令" }
    /// 「近 7 天 N 笔」 per entrance, counted from each entry's recorded source.
    public static func recentCount(_ entrance: Entrance, in ledger: Ledger, now: Date = Dates.now, days: Int = 7) -> Int {
        recentEntries([entrance], in: ledger, now: now, days: days).count
    }
    /// The bills the given entrances recorded in the last `days` days; 快速记账's headline adds these up.
    public static func recentEntries(_ entrances: [Entrance] = Entrance.allCases, in ledger: Ledger, now: Date = Dates.now, days: Int = 7) -> [Entry] {
        let start = Dates.addDays(-(days - 1), to: Dates.day(now))
        let sources = Set(entrances.flatMap { $0 == .siri ? [$0.rawValue, "快捷指令"] : [$0.rawValue] })
        return ledger.activeEntries.filter { sources.contains($0.source) && ($0.recordedAt ?? $0.date) >= start && ($0.recordedAt ?? $0.date) <= now }
    }
    /// 卡对应的账户 (S-Quick-Cards): every card seen in Apple Pay bills or given an account, with its
    /// bills in the last `days` days and the account it records to.
    public struct CardSummary: Equatable, Sendable, Identifiable {
        public var id: String { card }
        public let card: String
        public let recentCount: Int
        public let accountID: UUID?
        /// Some Apple Pay bill ever came from this card (else it was only given an account).
        public let everUsed: Bool
    }

    public static func cards(in ledger: Ledger, now: Date = Dates.now, days: Int = 30) -> [CardSummary] {
        let start = Dates.addDays(-(days - 1), to: Dates.day(now))
        var names: [String: String] = [:]   // card key → shown name
        var counts: [String: Int] = [:]
        var seen = Set<String>()
        for entry in ledger.activeEntries {
            guard let card = entry.quickCapture?.card?.trimmingCharacters(in: .whitespacesAndNewlines), !card.isEmpty else { continue }
            let key = cardKey(card)
            names[key] = names[key] ?? card
            seen.insert(key)
            let when = entry.quickCapture?.transactionDate ?? entry.recordedAt ?? entry.date
            if when >= start && when <= now { counts[key, default: 0] += 1 }
        }
        var accounts: [String: UUID] = [:]
        for (name, id) in ledger.preferences.quickCapture.cardAccounts {
            let key = cardKey(name)
            names[key] = name
            accounts[key] = id
        }
        return names.map { key, name in
            CardSummary(card: name, recentCount: counts[key, default: 0], accountID: accounts[key], everUsed: seen.contains(key))
        }.sorted { $0.recentCount == $1.recentCount ? $0.card < $1.card : $0.recentCount > $1.recentCount }
    }

    /// 卡对应的账户 · 选账户: later Apple Pay bills on this card go to `accountID`.
    public static func setAccount(_ accountID: UUID, forCard card: String, in ledger: inout Ledger) throws {
        let clean = card.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, ledger.accounts.contains(where: { $0.id == accountID && !$0.archived }) else {
            throw YubaiError.invalid("请选择账户。")
        }
        var next = ledger
        for name in next.preferences.quickCapture.cardAccounts.keys where cardKey(name) == cardKey(clean) {
            next.preferences.quickCapture.cardAccounts.removeValue(forKey: name)
        }
        next.preferences.quickCapture.cardAccounts[clean] = accountID
        try next.validate(); ledger = next
    }

    /// The account a card records to, looked up by the card's normalized key.
    public static func account(forCard card: String, in ledger: Ledger) -> UUID? {
        let map = ledger.preferences.quickCapture.cardAccounts
        if let exact = map[card] { return exact }
        let key = cardKey(card)
        return map.first { cardKey($0.key) == key }?.value
    }

    /// 卡对应的账户 · 左滑删除: the card's bills go to the default account again.
    public static func removeAccount(forCard card: String, in ledger: inout Ledger) {
        let key = cardKey(card)
        for name in ledger.preferences.quickCapture.cardAccounts.keys where cardKey(name) == key {
            ledger.preferences.quickCapture.cardAccounts.removeValue(forKey: name)
        }
    }

    /// 商户记到哪个分类 · 左滑删除: the merchant is guessed again like any other.
    public static func forgetMerchant(key: String, in ledger: inout Ledger) {
        ledger.classificationMemory.removeValue(forKey: key)
    }

    @discardableResult public static func record(_ drafts: [EntryDraft], in ledger: inout Ledger, source: String = "快捷指令", withoutOpeningApp: Bool = true, now: Date = Dates.now) throws -> [UUID] {
        guard !drafts.isEmpty else { return [] }
        var next = ledger
        var change = ChangeSet(source: source, reason: "记一笔", items: drafts.map(ChangeItem.addEntry)); change.createdAt = now
        try change.apply(to: &next)
        let ids = Set(drafts.map(\.id))
        for i in next.entries.indices where ids.contains(next.entries[i].id) {
            next.entries[i].quickCapture = QuickCaptureOrigin(withoutOpeningApp: withoutOpeningApp)
            if Classification.isPending(next.entries[i]) { next.entries[i].classificationReason = "没分类" }
        }
        try next.validate(); ledger = next; return drafts.map(\.id)
    }
    public static func applePayAmount(_ text: String) throws -> Int64 {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "CN¥", with: "¥", options: .caseInsensitive)
        guard clean.range(of: #"^[¥￥]?\s*\d+(?:,\d{3})*(?:\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let amount = try? Money.parse(clean), amount > 0 else { throw YubaiError.invalid("请核对付款金额。") }
        return amount
    }
    @discardableResult public static func applePay(merchant: String, amount: String, card: String, date: Date,
                                                  in ledger: inout Ledger, now: Date = Dates.now) throws -> (entry: Entry, inserted: Bool) {
        let cents = try applePayAmount(amount)
        let merchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines), card = card.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merchant.isEmpty, !card.isEmpty else { throw YubaiError.invalid("请填写商户和卡名。") }
        // 不按两分钟时间桶分组，跨桶重触发也能识别。软删除仍保留去重凭据。
        let identity = "apple-pay:" + LedgerCodec.checksum(try JSONEncoder().encode([cardKey(card), cardKey(merchant), String(cents)]))
        if let duplicate = ledger.entries.first(where: { $0.source == "Apple Pay" && $0.sourceIdentity == identity && abs(($0.quickCapture?.transactionDate ?? $0.date).timeIntervalSince(date)) <= 120 }) { return (duplicate, false) }
        let mapped = account(forCard: card, in: ledger)
        let account = mapped.flatMap { id in ledger.accounts.first { $0.id == id && !$0.archived } } ?? ManualBookkeeping.defaultAccount(in: ledger)
        guard let account else { throw YubaiError.invalid("请先添加账户。") }
        let rule = CategoryMemory.value(key(merchant), income: false, in: ledger)
        let choice = CategoryGuesser.guess(merchant, nature: .expense, date: date, in: ledger)
        let category = choice?.category
        var entry = Entry(date: date, amount: cents, accountID: account.id, title: merchant, category: category ?? Classification.pendingCategory)
        entry.subcategory = choice?.subcategory
        entry.purpose = merchant; entry.recordedAt = now; entry.source = "Apple Pay"; entry.sourceIdentity = identity
        entry.externalID = identity + ":" + String(date.timeIntervalSince1970)
        entry.classificationReason = category == nil ? "没分类" : (rule == nil ? "本机分类" : "商户分类")
        entry.quickCapture = QuickCaptureOrigin(merchant: merchant, card: card, transactionDate: date, withoutOpeningApp: true)
        var next = ledger; next.entries.append(entry); try next.validate(); ledger = next; return (entry, true)
    }
    public static func undo(entryID: UUID, in ledger: inout Ledger, now: Date = Dates.now) {
        guard let index = ledger.entries.firstIndex(where: { $0.id == entryID && $0.deletedAt == nil }) else { return }
        ledger.entries[index].deletedAt = now
    }
    public static func remember(merchant: String, category: String, income: Bool, in ledger: inout Ledger) throws {
        let merchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines), category = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merchant.isEmpty, !category.isEmpty else { throw YubaiError.invalid("请填写商户和分类。") }
        let normalized = key(merchant)
        let choice = CategoryMapping.match(category, in: ledger, income: income) ?? ledger.categoryAssignment(category: category, income: income)
        guard !normalized.isEmpty, ledger.selectableCategories.contains(where: { $0.name == choice.category && $0.income == income }) else { throw YubaiError.invalid("请选择已有分类。") }
        CategoryMemory.store(choice.path, key: normalized, income: income, in: &ledger)
    }
    public static func key(_ text: String) -> String { CategoryMemory.key(text) }
    public static func cardKey(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
}
extension Entry { public var hasNoCaptureCategory: Bool { Classification.isPending(self) } }

/// What a capture made outside the app (Siri, a shortcut, Apple Pay automation) says back on the lock screen or in
/// a notification. With the ledger lock on it says only this capture's amount and action: no bill details and no
/// figure about the whole ledger (还能花 / 超支 / 这个月花了).
public enum QuickCaptureNotice {
    /// The whole-ledger line under the result, or `nil` while the lock is on.
    public static func ledgerSummary(_ ledger: Ledger, now: Date = Dates.now) -> (title: String, amount: Int64)? {
        guard !ledger.preferences.lockEnabled else { return nil }
        let value = Finance.spendableBreakdown(ledger, now: now)
        return (value.headlineTitle, value.headlineAmount)
    }
    public static func notificationBody(entry: Entry, ledger: Ledger, now: Date = Dates.now) -> String {
        guard let summary = ledgerSummary(ledger, now: now) else { return "已记下 " + Money.text(entry.amount) }
        let category = entry.hasNoCaptureCategory ? "没分类" : Classification.displayCategory(entry.category)
        return "已记下 " + entry.specificName() + " " + Money.text(entry.amount) + " · " + category + " · " + ledger.accountName(entry.accountID)
            + "\n" + summary.title + " " + Money.text(summary.amount) + " · 轻点改一下"
    }
}

/// Vision 只提供文字行；金额、用途与日期的启发式在这里共用，导入与截图记保持一致。
public enum ReceiptTextParser {
    public struct Draft: Equatable, Sendable {
        public var date: Date; public var amount: Int64; public var title: String; public var nature: Nature
        public var dateNeedsReview: Bool; public var directionNeedsReview: Bool
        public init(date: Date, amount: Int64, title: String, nature: Nature = .expense, dateNeedsReview: Bool = false, directionNeedsReview: Bool = false) {
            self.date = date; self.amount = amount; self.title = title; self.nature = nature
            self.dateNeedsReview = dateNeedsReview; self.directionNeedsReview = directionNeedsReview
        }
        public func entryDraft(in ledger: Ledger, accountID: UUID) -> EntryDraft {
            let choice = CategoryGuesser.guess(title, nature: nature, date: date, in: ledger)
            return EntryDraft(date: date, amount: amount, amountConfirmed: true, nature: nature, accountID: accountID,
                       title: title, category: choice?.category ?? Classification.pendingCategory, subcategory: choice?.subcategory, purpose: title)
        }
    }
    public static func drafts(lines: [String], now: Date = Dates.now) -> [Draft] {
        let lines = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let payment = lines.contains { ["支付成功", "付款成功", "交易成功"].contains($0) }
        let ignored = ["余额", "合计", "总计", "优惠", "原价", "手续费", "单号", "订单", "卡号", "实付前"]
        let meta = ["支付", "付款", "微信", "支付宝", "交易", "账单", "金额", "详情", "服务", "时间", "收款方", "商户", "收入", "支出", "今天", "昨天"]
        func title(_ text: String) -> String? {
            var clean = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            for prefix in ["收款方", "商户名称", "商户", "用途", "付款给"] where clean.hasPrefix(prefix) {
                clean = String(clean.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            }
            for suffix in ["收入", "支出"] where clean.hasSuffix(suffix) { clean = String(clean.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces) }
            guard clean.count >= 2, clean.count < 60, clean.rangeOfCharacter(from: .decimalDigits) == nil,
                  !meta.contains(where: { clean == $0 || clean == $0 + "成功" || clean == $0 + "金额" || clean == $0 + "方式" }), !ignored.contains(where: clean.contains),
                  !["返回", "完成", "收支", "全部", "支付方式", "付款方式"].contains(clean) else { return nil }
            return clean
        }
        let regex = try! NSRegularExpression(pattern: #"(?:[¥￥]\s*[−\-+]?\d[\d,]*(?:\.\d{1,2})?|[−\-+]\s*\d[\d,]*(?:\.\d{1,2})?|(?<![\d.:])\d[\d,]*\.\d{2})(?![\d.:])"#)
        let datePattern = #"\d{4}[-/]\d{1,2}[-/]\d{1,2}(?: \d{1,2}:\d{2}(?::\d{2})?)?"#
        let dates = try! NSRegularExpression(pattern: datePattern)
        func inlineDate(_ line: String) -> Date? {
            guard let match = dates.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), let range = Range(match.range, in: line) else { return nil }
            return Dates.parse(String(line[range]))
        }
        var result: [Draft] = []; var currentDate = lines.compactMap { Dates.parse($0) ?? inlineDate($0) }.first
        for (index, original) in lines.enumerated() {
            if let date = Dates.parse(original) { currentDate = date; continue }
            if let date = inlineDate(original) { currentDate = date }
            if ignored.contains(where: original.contains) { continue }
            var line = original.replacingOccurrences(of: datePattern, with: " ", options: .regularExpression)
            // 时间、日期和长标识都不能变成金额。
            for pattern in [#"\d{1,2}:\d{2}(?::\d{2})?"#, #"\d{8,}"#, #"\d{1,2}月\d{1,2}日?"#] {
                line = line.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
            }
            for match in regex.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                guard let range = Range(match.range, in: line) else { continue }
                let raw = String(line[range]).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "+", with: "")
                guard let amount = try? Money.parse(raw, allowNegative: true), amount != 0 else { continue }
                let remaining = line.replacingCharacters(in: range, with: "")
                let adjacent = [index - 1, index + 1, index - 2, index + 2].filter { lines.indices.contains($0) }.compactMap { title(lines[$0]) }.first
                let purpose = title(remaining) ?? adjacent ?? "截图补记"
                let income = line.contains("收入") || line.contains("收款") || line.contains("+")
                let expense = payment || line.contains("支出") || line.contains("付款") || line.contains("支付") || line.contains("-") || line.contains("−")
                result.append(Draft(date: currentDate ?? now, amount: abs(amount), title: purpose, nature: income ? .income : .expense,
                                    dateNeedsReview: currentDate == nil, directionNeedsReview: !income && !expense))
                if payment { return result }
            }
        }
        return result
    }
    public static func table(lines: [String], now: Date = Dates.now) throws -> Data {
        let drafts = drafts(lines: lines, now: now)
        guard !drafts.isEmpty else { throw YubaiError.invalid("没认出金额") }
        var rows = ["日期,金额,收支,用途,备注"]
        for draft in drafts {
            let purpose = draft.title.replacingOccurrences(of: "\"", with: "\"\"")
            let note = (draft.dateNeedsReview ? "日期待核对 " : "") + (draft.directionNeedsReview ? "收支待核对" : "")
            rows.append("\(Dates.text(draft.date, time: true)),\(Money.input(draft.amount)),\(draft.nature.inflow ? "收入" : "支出"),\"\(purpose)\",\(note)")
        }
        return Data(rows.joined(separator: "\n").utf8)
    }
}
