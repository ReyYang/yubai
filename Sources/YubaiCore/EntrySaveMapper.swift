import Foundation

public enum EntryType: String, CaseIterable, Identifiable, Equatable, Sendable {
    case expense
    case income
    case transfer
    case deposit

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .expense: "支出"
        case .income: "收入"
        case .transfer: "转账"
        case .deposit: "存入"
        }
    }
}

public enum EntryException: String, CaseIterable, Equatable, Sendable {
    case reserve
    case reimbursement
    case split

    public var title: String {
        switch self {
        case .reserve: "从存着出"
        case .reimbursement: "待报销"
        case .split: "待 AA"
        }
    }

    public var pendingRecovery: PendingRecovery? {
        switch self {
        case .reserve: nil
        case .reimbursement: .reimbursement
        case .split: .split
        }
    }
}

/// Pure, Linux-portable arithmetic expression for the self-drawn entry keypad.
/// Enforces nine integer digits for each operand and the running total, with two decimal places.
public struct EntryAmountExpression: Equatable, Sendable {
    public static let maxIntegerDigits = 9
    public static let maxDecimalDigits = 2
    private static let maximumCents: Int64 = 99_999_999_999

    public private(set) var expression: String

    public init(expression: String = "0") {
        self.expression = expression.isEmpty ? "0" : expression
    }

    public init(cents: Int64, stripZeroDecimals: Bool = false) {
        if cents <= 0 {
            self.expression = "0"
        } else {
            self.expression = Self.editableString(for: cents, stripZeroDecimals: stripZeroDecimals)
        }
    }

    public var isEmpty: Bool {
        expression == "0" || expression.isEmpty
    }

    public var isExpression: Bool {
        expression.dropFirst().contains(where: { $0 == "+" || $0 == "-" })
    }

    public var evaluatedCents: Int64? {
        try? Self.evaluate(expression, allowTrailingOperator: true)
    }

    public var canSave: Bool {
        guard let cents = evaluatedCents else { return false }
        return cents > 0 && cents <= Self.maximumCents
    }

    public var formattedDisplay: String {
        Self.formatDisplay(expression)
    }

    public mutating func reset() {
        expression = "0"
    }

    @discardableResult
    public mutating func resolve() -> Int64? {
        guard let cents = try? Self.evaluate(expression, allowTrailingOperator: false) else { return nil }
        expression = Self.editableString(for: max(0, cents), stripZeroDecimals: false)
        return cents
    }

    public mutating func press(_ rawKey: String) {
        if rawKey == "⌫" {
            expression = expression.count > 1 ? String(expression.dropLast()) : "0"
            return
        }

        let key = rawKey == "−" ? "-" : rawKey
        if key == "+" || key == "-" {
            guard !isEmpty else { return }
            var next = expression
            if next.last == "+" || next.last == "-" {
                next.removeLast()
            }
            guard (try? Self.evaluate(next, allowTrailingOperator: false)) != nil else { return }
            expression = next + key
            return
        }

        let start = expression.lastIndex(where: { $0 == "+" || $0 == "-" }).map { expression.index(after: $0) } ?? expression.startIndex
        var operand = String(expression[start...])

        if key == "." {
            guard !operand.contains(".") else { return }
            operand = (operand.isEmpty ? "0" : operand) + "."
        } else if key == "00" {
            if let dot = operand.firstIndex(of: ".") {
                let decimals = operand.distance(from: dot, to: operand.endIndex) - 1
                if decimals == 0 {
                    operand += "00"
                } else if decimals == 1 {
                    operand += "0"
                } else {
                    return
                }
            } else {
                guard operand != "0", !operand.isEmpty else { return }
                guard operand.count + 2 <= Self.maxIntegerDigits else { return }
                operand += "00"
            }
        } else if key.count == 1, let ch = key.first, "0123456789".contains(ch) {
            if let dot = operand.firstIndex(of: ".") {
                let decimals = operand.distance(from: dot, to: operand.endIndex) - 1
                guard decimals < Self.maxDecimalDigits else { return }
                operand.append(ch)
            } else if operand == "0" {
                operand = String(ch)
            } else {
                guard operand.count < Self.maxIntegerDigits else { return }
                operand.append(ch)
            }
        } else {
            return
        }

        let candidate = String(expression[..<start]) + operand
        guard (try? Self.evaluate(candidate, allowTrailingOperator: false)) != nil else { return }
        expression = candidate
    }

    public static func evaluate(_ raw: String, allowTrailingOperator: Bool = false) throws -> Int64 {
        var text = raw.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        if allowTrailingOperator, text.count > 1, text.last == "+" || text.last == "-" {
            text.removeLast()
        }
        guard !text.isEmpty else { throw YubaiError.invalid("请输入金额。") }

        var total: Int64 = 0
        var operand = ""
        var sign: Int64 = 1

        func parseOperand(_ input: String) throws -> Int64 {
            guard !input.isEmpty else { throw YubaiError.invalid("请输入金额。") }
            let clean = input.hasSuffix(".") ? String(input.dropLast()) : input
            let parts = clean.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count <= 2 else { throw YubaiError.invalid("请输入有效金额。") }
            let intPart = String(parts[0])
            let fracPart = parts.count == 2 ? String(parts[1]) : ""
            guard !intPart.isEmpty, intPart.count <= maxIntegerDigits, fracPart.count <= maxDecimalDigits,
                  intPart.allSatisfy(\.isASCII), intPart.allSatisfy(\.isNumber),
                  fracPart.allSatisfy(\.isASCII), fracPart.allSatisfy(\.isNumber),
                  let whole = Int64(intPart) else {
                throw YubaiError.invalid("请输入有效金额，最多九位整数、两位小数。")
            }
            let paddedFrac = fracPart + String(repeating: "0", count: maxDecimalDigits - fracPart.count)
            let centsPart = Int64(paddedFrac) ?? 0
            return whole * 100 + centsPart
        }

        for (index, char) in text.enumerated() {
            if char == "+" || char == "-" {
                if index == 0 && char == "-" {
                    sign = -1
                    continue
                }
                total += try parseOperand(operand) * sign
                guard (-maximumCents...maximumCents).contains(total) else {
                    throw YubaiError.invalid("金额超出范围。")
                }
                operand = ""
                sign = (char == "+") ? 1 : -1
            } else {
                guard "0123456789.".contains(char) else {
                    throw YubaiError.invalid("请输入有效金额。")
                }
                operand.append(char)
            }
        }
        if !operand.isEmpty {
            total += try parseOperand(operand) * sign
        } else if !allowTrailingOperator {
            throw YubaiError.invalid("请输入完整金额。")
        }
        guard (-maximumCents...maximumCents).contains(total) else {
            throw YubaiError.invalid("金额超出范围。")
        }
        return total
    }

    public static func formatDisplay(_ expression: String) -> String {
        var tokens: [String] = []
        var current = ""
        for (index, char) in expression.enumerated() {
            if (char == "+" || char == "-"), index > 0 {
                if !current.isEmpty {
                    tokens.append(formatOperand(current))
                    current = ""
                }
                tokens.append(char == "-" ? "−" : "+")
            } else {
                current.append(char)
            }
        }
        if !current.isEmpty {
            tokens.append(formatOperand(current))
        }
        return tokens.joined(separator: " ")
    }

    private static func formatOperand(_ raw: String) -> String {
        let negative = raw.hasPrefix("-")
        let body = negative ? String(raw.dropFirst()) : raw
        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        let intDigits = String(parts.first ?? "0")
        let grouped = groupThousands(intDigits.isEmpty ? "0" : intDigits)
        let prefix = negative ? "−" : ""
        if parts.count == 2 {
            return prefix + grouped + "." + String(parts[1])
        }
        return prefix + grouped
    }

    private static func groupThousands(_ digits: String) -> String {
        guard digits.count > 3 else { return digits }
        var out = ""
        for (index, ch) in digits.reversed().enumerated() {
            if index > 0 && index % 3 == 0 {
                out.append(",")
            }
            out.append(ch)
        }
        return String(out.reversed())
    }

    public static func editableString(for cents: Int64, stripZeroDecimals: Bool = false) -> String {
        let magnitude = cents.magnitude
        let whole = magnitude / 100
        let frac = magnitude % 100
        let sign = cents < 0 ? "-" : ""
        if stripZeroDecimals && frac == 0 {
            return "\(sign)\(whole)"
        }
        return "\(sign)\(whole).\(frac < 10 ? "0" : "")\(frac)"
    }
}

public struct EntrySaveInput: Equatable, Sendable {
    public var type: EntryType
    public var amountCents: Int64
    /// Editing only: keep the bill's nature, both accounts (even a missing second one) and 存入 mark;
    /// amount, date and words still change.
    public var keepsRoute = false
    public var purpose: String
    public var category: String
    public var subcategory: String?
    public var accountID: UUID
    public var destinationAccountID: UUID?
    public var date: Date
    public var repeatMonthly: Bool
    public var exception: EntryException?
    public var incomeNextCycle: Bool
    public var personalExpenseCents: Int64?
    public var recordedNature: Nature?
    public var relatedEntryID: UUID?
    public var keepInFixedSavings: Bool
    /// Explicit side for cash ↔ investment entries (`.savings` = 从存着出/回存着, `.spendable` = 从还能花出/进还能花).
    public var savingsSide: SavingsSide? = nil
    public var preserveTime: Bool
    public var recoveryParticipants: [RecoveryParticipant]? = nil

    public init(
        type: EntryType,
        amountCents: Int64,
        purpose: String = "",
        category: String = Classification.pendingCategory,
        subcategory: String? = nil,
        accountID: UUID,
        destinationAccountID: UUID? = nil,
        date: Date,
        repeatMonthly: Bool = false,
        exception: EntryException? = nil,
        incomeNextCycle: Bool = false,
        personalExpenseCents: Int64? = nil,
        recordedNature: Nature? = nil,
        relatedEntryID: UUID? = nil,
        keepInFixedSavings: Bool = false,
        savingsSide: SavingsSide? = nil,
        preserveTime: Bool = false
    ) {
        self.type = type
        self.amountCents = amountCents
        self.purpose = purpose
        self.category = category
        self.subcategory = subcategory
        self.accountID = accountID
        self.destinationAccountID = destinationAccountID
        self.date = date
        self.repeatMonthly = repeatMonthly
        self.exception = exception
        self.incomeNextCycle = incomeNextCycle
        self.personalExpenseCents = personalExpenseCents
        self.recordedNature = recordedNature
        self.relatedEntryID = relatedEntryID
        self.keepInFixedSavings = keepInFixedSavings
        self.savingsSide = savingsSide
        self.preserveTime = preserveTime
    }
}

public enum EntryEffect: Equatable, Sendable {
    case reserve(Int64), monthly(Int64), split(Int64), reimbursement(Int64)

    public var text: String {
        switch self {
        case .reserve(let amount): "存着还剩 " + Money.text(amount, currency: false)
        case .monthly(let amount): "下期起每月先留 " + Money.text(amount, currency: false)
        case .split(let amount): "待收回 " + Money.text(amount, currency: false)
        case .reimbursement(let amount): "待收回 " + Money.text(amount, currency: false)
        }
    }

    public var warning: Bool {
        switch self {
        case .split, .reimbursement: true
        case .reserve, .monthly: false
        }
    }
}

public enum EntrySaveMapper {
    public static func effect(for input: EntrySaveInput, in ledger: Ledger, now: Date) -> EntryEffect? {
        guard input.recordedNature == nil, input.exception != nil || input.repeatMonthly,
              input.amountCents > 0 else { return nil }
        let amount = input.amountCents
        if input.type == .expense, let exception = input.exception {
            switch exception {
            case .reserve:
                var updated = ledger
                guard let change = try? makeChange(input, in: ledger, now: now),
                      (try? change.apply(to: &updated)) != nil else { return nil }
                return .reserve(updated.fixedSavingsTotal(now: now))
            case .split: return .split(amount - min(amount, max(0, input.personalExpenseCents ?? 0)))
            case .reimbursement: return .reimbursement(amount)
            }
        }
        if (input.type == .transfer || input.type == .deposit), input.exception == .reserve,
           ledger.accounts.contains(where: { $0.id == input.accountID && $0.holdsCash }),
           ledger.accounts.contains(where: { $0.id == input.destinationAccountID && $0.kind == .investment }) {
            var updated = ledger
            guard let change = try? makeChange(input, in: ledger, now: now),
                  (try? change.apply(to: &updated)) != nil else { return nil }
            return .reserve(updated.fixedSavingsTotal(now: now))
        }
        guard input.exception == nil, input.repeatMonthly,
              input.type == .expense || input.type == .deposit else { return nil }
        if input.type == .deposit {
            guard ledger.accounts.contains(where: { $0.id == input.destinationAccountID && $0.kind == .investment }) else { return nil }
        }
        return .monthly(amount)
    }

    /// Deposits credited toward this cycle's saving plan (manual `.cyclePlan` put-backs and legacy cash-deposit transfers).
    /// Investment buys and earmarked windfall income are excluded.
    public static func depositedThisCycle(in ledger: Ledger, now: Date, adding draftAmount: Int64, on draftDate: Date) -> Int64 {
        let cycle = Finance.cycle(in: ledger, now: now)
        func inCycle(_ date: Date) -> Bool { Dates.day(date) >= Dates.day(cycle.start) && Dates.day(date) <= Dates.day(cycle.end) }
        let accountsByID = Dictionary(uniqueKeysWithValues: ledger.accounts.map { ($0.id, $0) })
        let saved = ledger.planDeposits(accountsByID: accountsByID, now: .distantFuture)
            .filter { inCycle($0.date) }.reduce(Int64(0)) { $0 + $1.amount }
        return saved + (inCycle(draftDate) ? max(0, draftAmount) : 0)
    }

    public static func selectableAccounts(in ledger: Ledger, keeping selectedID: UUID? = nil) -> [Account] {
        ledger.visibleAccounts.filter { !$0.archived || $0.id == selectedID }
    }

    public static func edit(_ id: UUID, input: EntrySaveInput, in ledger: inout Ledger, now: Date) throws {
        try ManualBookkeeping.edit(editedEntry(id, input: input, in: ledger, now: now), in: &ledger, now: now)
    }

    /// The saved bill `id` as `input` would leave it, without touching the ledger: what 编辑账单 previews
    /// (记完余额) and what `edit` saves.
    public static func editedEntry(_ id: UUID, input: EntrySaveInput, in ledger: Ledger, now: Date) throws -> Entry {
        guard let original = ledger.entries.first(where: { $0.id == id && $0.deletedAt == nil }) else {
            throw YubaiError.invalid("找不到账单。")
        }
        var input = input
        input.preserveTime = true
        input.repeatMonthly = false
        if input.keepsRoute {
            // Shape the amount and date through the plain path; the route itself is the original's.
            input.recordedNature = nil
            input.type = .expense
            input.exception = nil
            input.accountID = original.accountID
            input.category = original.category
            input.subcategory = original.subcategory
        }
        let change = try makeChange(input, in: ledger, now: now)
        guard case .addEntry(var draft)? = change.items.first else { throw YubaiError.invalid("无法编辑这笔账单。") }
        if input.keepsRoute {
            draft.nature = original.nature
            draft.accountID = original.accountID
            draft.otherAccountID = original.otherAccountID
            draft.intoFixedSavings = original.intoFixedSavings
            draft.fromReserve = original.fromReserve
            draft.savingsSide = original.savingsSide
            if let side = input.savingsSide {
                let accountsByID = Dictionary(uniqueKeysWithValues: ledger.accounts.map { ($0.id, $0) })
                let src = accountsByID[original.accountID]
                let dst = original.otherAccountID.flatMap { accountsByID[$0] }
                let isInvestBuy = (original.nature == .investBuy && src?.holdsCash == true)
                    || (original.nature == .transfer && src?.holdsCash == true && dst?.kind == .investment)
                let isInvestSell = (original.nature == .investSell && src?.holdsCash == true)
                    || (original.nature == .transfer && src?.kind == .investment && dst?.holdsCash == true)
                if isInvestBuy {
                    draft.savingsSide = side
                    draft.fromReserve = (side == .savings)
                    draft.intoFixedSavings = false
                } else if isInvestSell {
                    draft.savingsSide = side
                    draft.intoFixedSavings = (side == .savings)
                    draft.fromReserve = false
                }
            }
            draft.pendingRecovery = original.pendingRecovery
            draft.personalExpense = original.personalExpense
            draft.countsFromCycleStart = original.countsFromCycleStart
            draft.category = original.category
            draft.subcategory = original.subcategory
        }
        var edited = original
        edited.nature = draft.nature
        edited.amount = draft.amount
        edited.date = draft.date
        edited.accountID = draft.accountID
        // A matched far-side posting day belongs to that account only; another destination posts on the bill's date.
        if draft.otherAccountID != original.otherAccountID { edited.otherDate = nil }
        // YHU-34: moved to another day, both sides move together, so one side never lands across its account's check alone.
        else if let far = original.otherDate, !Dates.calendar.isDate(edited.date, inSameDayAs: original.date) {
            edited.otherDate = far.addingTimeInterval(edited.date.timeIntervalSince(original.date))
        }
        edited.otherAccountID = draft.otherAccountID
        let sides = Set([edited.accountID, edited.otherAccountID].compactMap { $0 })
        edited.inReconciledBalance = edited.inReconciledBalance.flatMap { ids in
            let kept = ids.filter(sides.contains)
            return kept.isEmpty ? nil : kept
        }
        edited.intoFixedSavings = draft.intoFixedSavings
        edited.fromReserve = draft.fromReserve
        edited.savingsSide = draft.savingsSide
        edited.pendingRecovery = draft.pendingRecovery
        edited.personalExpense = draft.personalExpense ?? (draft.nature == original.nature ? original.personalExpense : nil)
        if original.pendingRecovery == .split, edited.pendingRecovery != .split {
            // 个人实付 only meant something while the bill was 待 AA: without it the whole payment is the person's again,
            // unless a linked rent sets the share.
            edited.personalExpense = nil
            LedgerOperations.recordPersonalShare(&edited, ledger: ledger)
        }
        if edited.pendingRecovery != .split {
            edited.recoveryParticipants = nil
        } else if edited.amount != original.amount || edited.personalExpense != original.personalExpense || original.pendingRecovery != .split {
            let people = original.recoveryParticipants ?? draft.recoveryParticipants ?? []
            edited.recoveryParticipants = try EntryRecovery.redistribute(
                people, originalID: id, pending: EntryRecovery.pendingAmount(for: edited), in: ledger)
        }
        edited.countsFromCycleStart = draft.countsFromCycleStart
        edited.category = draft.category
        edited.subcategory = draft.subcategory
        edited.subcategoryUserEdited = true
        if !input.purpose.isEmpty && input.purpose != original.displayTitle { edited.purpose = input.purpose }
        // A bill with no words of its own is named by its category: recategorized, it takes the new name.
        if original.ownTitle == nil, input.purpose.isEmpty { edited.title = draft.title }
        // YHU-34: a 调整 is what a balance check worked out. Turned into spending or given another amount, day or account,
        // the checked balance and the history behind it would no longer agree; checking the balance again is the way.
        if original.kind == .adjustment, edited.nature != original.nature || edited.amount != original.amount
            || edited.accountID != original.accountID || edited.date != original.date {
            throw YubaiError.invalid("余额校准跟着核对余额走，不能改成收支或改金额、日期、账户；要改请重新核对余额。")
        }
        if edited.nature != original.nature {
            edited.relatedEntryID = nil
            edited.planID = nil
            edited.occurrence = nil
            edited.rentID = nil
            edited.rentPeriod = nil
        }
        return edited
    }

    public static func makeChange(_ input: EntrySaveInput, in ledger: Ledger, now: Date = Dates.now) throws -> ChangeSet {
        guard let source = ledger.accounts.first(where: { $0.id == input.accountID }) else {
            throw YubaiError.invalid("先选择一个账户。")
        }
        let cents = input.amountCents
        guard cents > 0 else { throw YubaiError.invalid("请核对金额。") }
        let effectiveRepeat = input.repeatMonthly && input.exception == nil

        func patchDraft(_ change: inout ChangeSet, transform: (inout EntryDraft) -> Void) {
            change.items = change.items.map { item in
                guard case .addEntry(var draft) = item else { return item }
                if input.preserveTime { draft.date = input.date }
                transform(&draft)
                return .addEntry(draft)
            }
        }

        if let nature = input.recordedNature {
            let category = nature.paired ? "内部移动" : input.category
            var source = source
            var destination = input.destinationAccountID.flatMap { id in ledger.accounts.first { $0.id == id } }
            // The sheet hands 从 → 到. An inflow pair (赎回、借入、收回借款) is stored on its receiving cash account,
            // so a route given in money-flow order is turned around; one already in storage order stays.
            if nature.paired, nature.inflow, let incoming = destination, incoming.holdsCash, !source.holdsCash {
                destination = source
                source = incoming
            }
            let isInvestBuy = (nature == .investBuy && source.holdsCash)
                || (nature == .transfer && source.holdsCash && destination?.kind == .investment)
            let isInvestSell = (nature == .investSell && source.holdsCash)
                || (nature == .transfer && source.kind == .investment && destination?.holdsCash == true)
            let resolvedSide: SavingsSide? = isInvestBuy
                ? (input.savingsSide ?? (input.exception == .reserve ? .savings : .spendable))
                : isInvestSell
                    ? (input.savingsSide ?? (input.keepInFixedSavings ? .savings : .spendable))
                    : nil
            let intoFixedSavings = isInvestSell
                ? (resolvedSide == .savings)
                : ((nature == .income || nature == .transfer) && input.keepInFixedSavings)
            let fromReserve = isInvestBuy
                ? (resolvedSide == .savings)
                : (nature == .expense && input.exception == .reserve)
            var change = try ManualBookkeeping.change(
                amount: cents, nature: nature, accountID: source.id, otherAccountID: destination?.id ?? input.destinationAccountID,
                day: input.date, purpose: input.purpose, category: category, now: now,
                intoFixedSavings: intoFixedSavings, fromReserve: fromReserve
            )
            patchDraft(&change) { draft in
                draft.subcategory = nature.paired ? nil : input.subcategory
                if let resolvedSide { draft.savingsSide = resolvedSide }
            }
            if nature == .refund, let original = input.relatedEntryID,
               case .addEntry(let draft)? = change.items.first {
                guard ledger.entries.contains(where: { $0.id == original && $0.deletedAt == nil && $0.nature == .expense }) else {
                    throw YubaiError.invalid("找不到原始支出。")
                }
                change.items.append(.linkRefund(refund: draft.id, original: original))
            }
            return change
        }

        switch input.type {
        case .expense:
            let resolvedCategory = Classification.isPending(input.category) ? Classification.pendingCategory : input.category
            let sub = input.subcategory
            let fromReserve = input.exception == .reserve
            let pendingRecovery = input.exception?.pendingRecovery
            let myShare: Int64? = pendingRecovery == .split
                ? input.personalExpenseCents.map { min(cents, max(0, $0)) }
                : nil

            var change: ChangeSet
            if effectiveRepeat {
                change = try FixedFlows.monthlyEntryChange(
                    amount: cents,
                    nature: .expense,
                    accountID: source.id,
                    day: input.date,
                    purpose: input.purpose,
                    category: resolvedCategory,
                    now: now,
                    intoFixedSavings: false
                )
            } else {
                change = try ManualBookkeeping.change(
                    amount: cents,
                    nature: .expense,
                    accountID: source.id,
                    day: input.date,
                    purpose: input.purpose,
                    category: resolvedCategory,
                    now: now,
                    intoFixedSavings: false,
                    fromReserve: fromReserve
                )
            }
            patchDraft(&change) { draft in
                draft.subcategory = sub
                draft.categoryUserEdited = true
                draft.pendingRecovery = pendingRecovery
                draft.personalExpense = myShare
                if let myShare, myShare < cents {
                    draft.recoveryParticipants = input.recoveryParticipants
                        ?? [RecoveryParticipant(name: "TA", amount: cents - myShare)]
                }
            }
            return change

        case .income:
            let resolvedCategory = Classification.isPending(input.category) ? Classification.pendingCategory : input.category
            let sub = input.subcategory
            let countsFromCycleStart: Date?
            if input.incomeNextCycle {
                let info = Finance.cycleInfo(in: ledger, now: input.date)
                countsFromCycleStart = Dates.day(Dates.addDays(1, to: info.end))
            } else {
                countsFromCycleStart = nil
            }

            var change: ChangeSet
            if effectiveRepeat {
                change = try FixedFlows.monthlyEntryChange(
                    amount: cents,
                    nature: .income,
                    accountID: source.id,
                    day: input.date,
                    purpose: input.purpose,
                    category: resolvedCategory,
                    now: now,
                    intoFixedSavings: input.keepInFixedSavings
                )
            } else {
                change = try ManualBookkeeping.change(
                    amount: cents,
                    nature: .income,
                    accountID: source.id,
                    day: input.date,
                    purpose: input.purpose,
                    category: resolvedCategory,
                    now: now,
                    intoFixedSavings: input.keepInFixedSavings,
                    fromReserve: false
                )
            }
            patchDraft(&change) { draft in
                draft.subcategory = sub
                draft.categoryUserEdited = true
                draft.countsFromCycleStart = countsFromCycleStart
            }
            return change

        case .transfer:
            guard let destID = input.destinationAccountID,
                  let destination = ledger.accounts.first(where: { $0.id == destID }),
                  destination.id != source.id else {
                throw YubaiError.invalid("转账的两个账户必须不同。")
            }
            // 从 → 到 decides the nature and the stored order, exactly as imports and merges do.
            let route = Nature.pairedRoute(from: source, to: destination)
            let nature = route.nature
            let isInvestBuy = nature == .investBuy
            let isInvestSell = nature == .investSell
            let resolvedSide: SavingsSide? = isInvestBuy
                ? (input.savingsSide ?? (input.exception == .reserve ? .savings : .spendable))
                : isInvestSell
                    ? (input.savingsSide ?? (input.keepInFixedSavings ? .savings : .spendable))
                    : nil
            let fromReserve = isInvestBuy && resolvedSide == .savings
            let intoFixedSavings = isInvestSell && resolvedSide == .savings
            var change = try ManualBookkeeping.change(
                amount: cents,
                nature: nature,
                accountID: route.accountID,
                otherAccountID: route.otherAccountID,
                day: input.date,
                purpose: input.purpose,
                category: "内部移动",
                now: now,
                intoFixedSavings: intoFixedSavings,
                fromReserve: fromReserve
            )
            patchDraft(&change) { draft in
                if let resolvedSide { draft.savingsSide = resolvedSide }
            }
            return change

        case .deposit:
            guard let destID = input.destinationAccountID,
                  let destination = ledger.accounts.first(where: { $0.id == destID }),
                  destination.id != source.id else {
                throw YubaiError.invalid("存入的两个账户必须不同。")
            }
            guard source.kind == .cash || source.kind == .bank,
                  [.investment, .bank, .cash].contains(destination.kind) else {
                throw YubaiError.invalid("请选择可存入的账户。")
            }
            let isInvestBuy = destination.kind == .investment
            let nature: Nature = isInvestBuy ? .investBuy : .transfer
            let intoFixedSavings = !isInvestBuy
            let resolvedSide: SavingsSide? = isInvestBuy
                ? (input.savingsSide ?? (input.exception == .reserve ? .savings : .spendable))
                : nil
            let fromReserve = isInvestBuy && resolvedSide == .savings

            var change: ChangeSet
            if effectiveRepeat && nature != .transfer {
                change = try FixedFlows.monthlyEntryChange(
                    amount: cents,
                    nature: nature,
                    accountID: source.id,
                    otherAccountID: destination.id,
                    day: input.date,
                    purpose: input.purpose,
                    category: "内部移动",
                    now: now,
                    intoFixedSavings: intoFixedSavings
                )
            } else {
                change = try ManualBookkeeping.change(
                    amount: cents,
                    nature: nature,
                    accountID: source.id,
                    otherAccountID: destination.id,
                    day: input.date,
                    purpose: input.purpose,
                    category: "内部移动",
                    now: now,
                    intoFixedSavings: intoFixedSavings,
                    fromReserve: fromReserve
                )
            }
            patchDraft(&change) { draft in
                if let resolvedSide {
                    draft.savingsSide = resolvedSide
                    draft.fromReserve = fromReserve
                }
            }
            return change
        }
    }
}

/// YHU-34: what 记下 asks before a new bill is written. A balance checked earlier the same day may already hold the bill
/// (a 转账 / 还款 typed in afterwards, or a bill deleted and typed again): only the person knows, so the sheet asks once
/// instead of a hidden second-level timestamp deciding. A repayment that leaves a card holding a large overpayment is
/// usually a slip of the amount or the card.
public struct EntrySaveCheck: Equatable, Sendable {
    /// Accounts checked earlier today whose checked balance may already hold this bill.
    public var reconciledAccounts: [Account] = []
    /// The card a repayment would leave in credit, and by how much.
    public var overpaidCard: Account?
    public var overpayment: Int64 = 0
    public init() {}
    /// Below this, a card left in credit is rounding or a refund on its way, not a slip.
    public static let overpaymentNotice: Int64 = 10_000

    /// `heldIn`: accounts the person already said hold this bill in their checked balance. Their balance does not move,
    /// so a card among them is never warned about an overpayment.
    public static func check(_ change: ChangeSet, in ledger: Ledger, now: Date, heldIn: Set<UUID> = []) -> EntrySaveCheck {
        var result = EntrySaveCheck()
        let accountsByID = Dictionary(uniqueKeysWithValues: ledger.accounts.map { ($0.id, $0) })
        for case .addEntry(let draft) in change.items {
            var entry = Entry(date: draft.date, amount: draft.amount, nature: draft.nature, accountID: draft.accountID, title: draft.title)
            entry.otherAccountID = draft.otherAccountID
            entry.recordedAt = now
            for id in [draft.accountID, draft.otherAccountID].compactMap({ $0 }) {
                guard let account = accountsByID[id], !account.archived else { continue }
                if mayAlreadyHold(entry, account: account, in: ledger, now: now), !result.reconciledAccounts.contains(where: { $0.id == id }) {
                    result.reconciledAccounts.append(account)
                }
                let delta = entry.delta(for: id)
                let held = heldIn.contains(id) && result.reconciledAccounts.contains(where: { $0.id == id })
                if account.kind == .credit, !held, delta > 0, entry.date <= now, result.overpaidCard == nil {
                    let before = Finance.balance(account, in: ledger, at: now)
                    let after = before + delta
                    if after >= overpaymentNotice, after > before {
                        result.overpaidCard = account
                        result.overpayment = after
                    }
                }
            }
        }
        return result
    }

    /// Same day as the account's latest check (not its opening), on or before now, and either a move between accounts
    /// or the same amount as a bill on that account that was inside the checked balance and has been deleted since.
    static func mayAlreadyHold(_ entry: Entry, account: Account, in ledger: Ledger, now: Date) -> Bool {
        let anchor = account.anchorDate
        guard account.reconciled, anchor <= now, entry.date <= now,
              Dates.day(entry.date) == Dates.day(anchor),
              account.openingDate.map({ abs($0.timeIntervalSince(anchor)) >= 1 }) ?? true else { return false }
        if entry.nature.paired { return true }
        return ledger.entries.contains { old in
            guard let deleted = old.deletedAt, deleted >= anchor, old.amount == entry.amount, old.delta(for: account.id) != 0 else { return false }
            let posting = old.postingDate(for: account.id)
            return Dates.day(posting) == Dates.day(anchor) && !account.includes(old, posting: posting)
        }
    }

    /// The person said the bill was already in these accounts' checked balances: it is kept as a record only there.
    public static func markInReconciledBalance(_ change: ChangeSet, accountIDs: [UUID], in ledger: inout Ledger) {
        guard !accountIDs.isEmpty else { return }
        let ids = Set(change.items.compactMap { item -> UUID? in if case .addEntry(let draft) = item { return draft.id }; return nil })
        for index in ledger.entries.indices where ids.contains(ledger.entries[index].id) {
            let entry = ledger.entries[index]
            let sides = Set([entry.accountID, entry.otherAccountID].compactMap { $0 })
            let kept = accountIDs.filter(sides.contains)
            ledger.entries[index].inReconciledBalance = kept.isEmpty ? nil : kept
        }
    }
}
