import Foundation

public struct FixedFlowEdit: Equatable, Sendable {
    public var title: String; public var amount: Int64; public var frequency: Frequency; public var date: Date
    public var accountID: UUID?; public var category: String; public var installments: Int?
    public var monthlyDay: Int? = nil
    public var intoFixedSavings = false
    /// A manually picked brand icon; nil follows the name (`BrandIcons.match`).
    public var iconSlug: String? = nil
    public var autoPay: Bool; public var estimated: Bool; public var inflow: Bool; public var stopped: Bool
}

public enum FixedFlowEditError: LocalizedError, Equatable, Sendable {
    case noChanges
    public var errorDescription: String? { "没有改动。" }
}

extension FixedFlows {
    /// Installments always means the total, including retained linked periods.
    public static func edit(planID: UUID, in ledger: Ledger, now: Date = Dates.now) -> FixedFlowEdit? {
        guard let plan = ledger.plans.first(where: { $0.id == planID }) else { return nil }
        let payments = FixedFlowPayments(in: ledger, now: now)
        let end = Date(timeIntervalSince1970: 7_258_118_400)
        let schedule = plan.schedule(through: end)
        let pending = schedule.first { !plan.isSkipped(on: $0.date) && payments.remaining(for: plan, on: $0.date) > 0 }
        let date: Date
        if let pending { date = pending.date }
        else {
            var unlimited = plan; unlimited.installments = nil; unlimited.endDate = nil
            let boundary = max(Dates.day(now), Dates.day(schedule.last?.date ?? now))
            date = unlimited.nextScheduledDate(after: Dates.addDays(1, to: boundary).addingTimeInterval(-0.001)) ?? plan.dueDate
        }
        return FixedFlowEdit(title: plan.title, amount: payments.amount(for: plan), frequency: plan.frequency,
                             date: Dates.day(date), accountID: plan.accountID,
                             category: plan.category, installments: plan.installments, monthlyDay: plan.monthlyDay, intoFixedSavings: plan.intoFixedSavings, iconSlug: plan.iconSlug, autoPay: plan.autoPay,
                             estimated: plan.estimated, inflow: plan.inflow,
                             stopped: !plan.active || ((plan.stoppedAt ?? plan.endDate).map { $0 <= now } ?? false))
    }

    public static func categories(inflow: Bool, in ledger: Ledger) -> [String] {
        ledger.categoryNames(income: inflow)
    }

    public static func update(planID: UUID, title: String, amount: Int64, frequency: Frequency, date: Date,
                              accountID: UUID?, category: String, installments: Int?, autoPay: Bool, estimated: Bool,
                              in ledger: Ledger, now: Date = Dates.now, intoFixedSavings: Bool? = nil, monthlyDay: Int? = nil,
                              iconSlug: String?? = nil) throws -> ChangeSet {
        guard let old = ledger.plans.first(where: { $0.id == planID }), let edit = edit(planID: planID, in: ledger, now: now) else {
            throw YubaiError.invalid("找不到要修改的安排。")
        }
        guard validDate(date), validDate(now) else { throw YubaiError.invalid("资金安排的日期无效。") }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        // `iconSlug` nil keeps the stored icon; `.some(nil)` (or an empty slug) clears it back to following the name.
        let icon = iconSlug.map { $0.flatMap { $0.isEmpty ? nil : $0 } } ?? old.iconSlug
        guard icon != old.iconSlug || (monthlyDay != nil && monthlyDay != old.monthlyDay) || title != edit.title || amount != edit.amount || frequency != edit.frequency || Dates.day(date) != edit.date ||
                accountID != edit.accountID || category != edit.category || installments != edit.installments ||
                autoPay != edit.autoPay || estimated != edit.estimated || (intoFixedSavings ?? old.intoFixedSavings) != old.intoFixedSavings else { throw FixedFlowEditError.noChanges }
        var plan = old
        plan.title = title; plan.iconSlug = icon
        // Only the name or the icon: nothing about money or dates moved, so the plan is not reconciled again
        // (settled installments, skips, and the rest stay exactly as they are).
        let looksOnly = (monthlyDay == nil || monthlyDay == old.monthlyDay) && amount == edit.amount && frequency == edit.frequency &&
            Dates.day(date) == edit.date && accountID == edit.accountID && category == edit.category && installments == edit.installments &&
            autoPay == edit.autoPay && estimated == edit.estimated && (intoFixedSavings ?? old.intoFixedSavings) == old.intoFixedSavings
        if looksOnly {
            try validateUpdate(plan, replacing: old, in: ledger)
            return try updateChange(plan, in: ledger, now: now)
        }
        if frequency == .yearly && old.frequency != .yearly { plan.yearlyReserveSince = Dates.day(now) }
        plan.intoFixedSavings = plan.inflow && plan.nature == .income && (intoFixedSavings ?? old.intoFixedSavings)
        // Saving another field must not overwrite an estimate's stored fallback.
        if amount != edit.amount || estimated != edit.estimated { plan.amount = amount }
        plan.frequency = frequency; plan.accountID = accountID; plan.category = category
        plan.installments = installments; plan.autoPay = autoPay; plan.estimated = estimated
        if frequency != edit.frequency || Dates.day(date) != edit.date || (monthlyDay != nil && monthlyDay != old.monthlyDay) {
            plan.dueDate = Dates.day(date)
            plan.monthlyDay = frequency == .monthly ? monthlyDay ?? Dates.calendar.component(.day, from: date) : nil
            if let monthlyDay, frequency == .monthly {
                let calendar = Dates.calendar
                let oldDay = old.monthlyDay ?? calendar.component(.day, from: old.dueDate)
                let month = calendar.dateInterval(of: .month, for: now)!
                let dateFromDayPicker = calendar.isDate(date, equalTo: edit.date, toGranularity: .month)
                if Payday.isSalaryPlan(old), monthlyDay != oldDay, dateFromDayPicker, old.dueDate < month.end {
                    let oldOccurrence = Payday.nominalDate(day: oldDay, inMonthOf: now)
                    let received = ledger.entries.contains {
                        $0.deletedAt == nil && $0.planID == old.id &&
                            $0.occurrence.map { old.originalOccurrenceDate(on: $0) == oldOccurrence } == true
                    }
                    let start = received ? month.end : month.start
                    plan.dueDate = Payday.nominalDate(day: monthlyDay, inMonthOf: start)
                } else {
                    plan.dueDate = Payday.nominalDate(day: monthlyDay, inMonthOf: date)
                }
            }
        }
        plan = try replacement(plan, replacing: old, amountChanged: amount != edit.amount, in: ledger, now: now)
        return try updateChange(plan, in: ledger, now: now)
    }

    private static func updateChange(_ plan: Plan, in ledger: Ledger, now: Date) throws -> ChangeSet {
        var change = ChangeSet(source: "用户操作", reason: "修改安排「\(plan.title)」", items: [.updatePlan(plan)])
        change.createdAt = now
        var preview = ledger; try change.apply(to: &preview)
        return change
    }

    /// Saves an editor's form: `opening` is what it showed when it opened, `edited` what it holds now. Only the
    /// fields the person changed are applied, onto the plan as it is now, so a save after sync settled or skipped an
    /// installment, or changed another field, never writes the stale opening values back (a rename keeps the
    /// schedule, installments and skips exactly). `monthlyDay` here is the editor's 1–31 day, not the plan's optional.
    public static func update(planID: UUID, edited: FixedFlowEdit, opening: FixedFlowEdit, in ledger: Ledger,
                              now: Date = Dates.now) throws -> ChangeSet {
        guard let current = edit(planID: planID, in: ledger, now: now) else { throw YubaiError.invalid("找不到要修改的安排。") }
        func pick<T: Equatable>(_ field: KeyPath<FixedFlowEdit, T>) -> T {
            edited[keyPath: field] != opening[keyPath: field] ? edited[keyPath: field] : current[keyPath: field]
        }
        let frequency = pick(\.frequency)
        let monthly = frequency == .monthly
        // A monthly plan's day is picked on the grid: it is moved only when the person moved that day or switched to
        // monthly in this editor. Judged from edited against opening alone: a plan that sync made monthly meanwhile
        // keeps its own day.
        let dayMoved = edited.frequency == .monthly &&
            (edited.frequency != opening.frequency || edited.monthlyDay != opening.monthlyDay)
        let date = !monthly && edited.date != opening.date ? edited.date : current.date
        return try update(planID: planID, title: pick(\.title), amount: pick(\.amount), frequency: frequency, date: date,
                          accountID: pick(\.accountID), category: pick(\.category), installments: pick(\.installments),
                          autoPay: pick(\.autoPay), estimated: pick(\.estimated), in: ledger, now: now,
                          intoFixedSavings: pick(\.intoFixedSavings), monthlyDay: dayMoved ? edited.monthlyDay : nil,
                          iconSlug: .some(pick(\.iconSlug)))
    }

    private static func validDate(_ date: Date) -> Bool { (-2_208_988_800...7_258_118_400).contains(date.timeIntervalSince1970) }

    static func validateUpdateFields(_ plan: Plan) throws {
        guard !plan.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw YubaiError.invalid("安排名字不能为空。") }
        guard plan.amount > 0, plan.amount <= Money.limit else { throw YubaiError.invalid("安排金额必须大于零且在有效范围内。") }
        guard validDate(plan.dueDate), plan.endDate.map(validDate) ?? true, plan.stoppedAt.map(validDate) ?? true,
              plan.autoPaySince.map(validDate) ?? true, plan.yearlyReserveSince.map(validDate) ?? true, plan.estimatedAmountSince.map(validDate) ?? true,
              plan.previousOccurrences.allSatisfy(validDate), plan.settledOccurrences.allSatisfy(validDate),
              plan.skippedOccurrences.allSatisfy(validDate) else { throw YubaiError.invalid("资金安排的日期无效。") }
        guard plan.installments.map({ $0 > 0 }) ?? true else { throw YubaiError.invalid("共几期必须大于零。") }
        guard plan.monthlyDay.map({ (1...31).contains($0) && plan.frequency == .monthly }) ?? true else { throw YubaiError.invalid("资金安排的日期无效。") }
        guard !plan.autoPay || plan.accountID != nil else { throw YubaiError.invalid("自动记需要选择账户。") }
    }

    static func validateUpdate(_ proposed: Plan, replacing old: Plan, in ledger: Ledger) throws {
        try validateUpdateFields(proposed)
        guard proposed.inflow == old.inflow, proposed.nature.inflow == old.nature.inflow else {
            throw YubaiError.invalid("不能把要付改为要收，或把要收改为要付。")
        }
        guard proposed.accountID == nil || ledger.accounts.contains(where: { $0.id == proposed.accountID }) else {
            throw YubaiError.invalid("资金安排的账户不存在。")
        }
    }

    static func replacement(_ proposed: Plan, replacing old: Plan, amountChanged: Bool, in ledger: Ledger, now: Date) throws -> Plan {
        try validateUpdate(proposed, replacing: old, in: ledger)
        var plan = proposed; plan.title = plan.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let payments = FixedFlowPayments(in: ledger, now: now)
        let linked = Set(ledger.entries.compactMap { entry -> FixedFlowPaymentKey? in
            guard entry.deletedAt == nil, entry.planID == old.id, let date = entry.occurrence,
                  old.occurrenceIndex(on: date) != nil else { return nil }
            return FixedFlowPaymentKey(id: old.id, day: Dates.day(date))
        })
        plan.settledOccurrences = Array(Set(old.settledOccurrences + linked.filter {
            !old.isSkipped(on: $0.day) && payments.plans[$0, default: 0] > 0 && payments.remaining(for: old, on: $0.day) == 0
        }.map(\.day))).sorted()
        let rescheduled = Dates.day(plan.dueDate) != Dates.day(old.dueDate) || plan.frequency != old.frequency ||
            plan.monthlyDay != old.monthlyDay && (plan.frequency != .monthly || plan.monthlyDay != Dates.calendar.component(.day, from: old.dueDate) || old.monthlyDay != nil)
        if rescheduled { plan.occurrenceDateOverrides = nil }
        plan.previousOccurrences = rescheduled ? Array(Set(old.previousOccurrences + linked.map(\.day))).sorted() : old.previousOccurrences
        if let total = plan.installments {
            guard total >= plan.previousOccurrences.count else { throw YubaiError.invalid("共几期不能少于已保留的期数。") }
        }
        if rescheduled || plan.installments != old.installments {
            plan.skippedOccurrences = old.skippedOccurrences.filter { plan.occurrenceIndex(on: $0) != nil }
        }
        guard linked.allSatisfy({ plan.occurrenceIndex(on: $0.day) != nil }) else { throw YubaiError.invalid("共几期不能移除已经记过的期。") }
        let backdated = rescheduled && Dates.day(plan.dueDate) < Dates.day(now)
        plan.autoPaySince = plan.autoPay && (!old.autoPay || backdated) ? Dates.day(now) : old.autoPaySince
        plan.estimatedAmountSince = plan.estimated && amountChanged ? now : old.estimatedAmountSince
        return plan
    }

    /// When editing moves a plan's schedule to a date earlier than today in the current month (YHU-11 3A),
    /// returns that backdated due date so the editor can show the calm single-line status note below the schedule card.
    public static func backdatedPendingDate(planID: UUID, edited: FixedFlowEdit, opening: FixedFlowEdit,
                                            in ledger: Ledger, now: Date = Dates.now) -> Date? {
        let scheduleMoved = edited.frequency != opening.frequency
            || (edited.frequency == .monthly && edited.monthlyDay != opening.monthlyDay)
            || (edited.frequency != .monthly && Dates.day(edited.date) != Dates.day(opening.date))
        guard scheduleMoved else { return nil }
        guard let change = try? update(planID: planID, edited: edited, opening: opening, in: ledger, now: now) else { return nil }
        var preview = ledger
        guard (try? change.apply(to: &preview)) != nil else { return nil }
        let today = Dates.day(now)
        let existingDueDays = Set(
            month(containing: now, in: ledger, asOf: now).occurrences
                .filter { $0.planID == planID && $0.state == .due }
                .map { Dates.day($0.date) }
        )
        return month(containing: now, in: preview, asOf: now).occurrences
            .first { $0.planID == planID && $0.state == .due && Dates.day($0.date) < today && !existingDueDays.contains(Dates.day($0.date)) }?
            .date
    }

    static func describeUpdate(_ plan: Plan, in ledger: Ledger) -> String {
        guard let old = ledger.plans.first(where: { $0.id == plan.id }) else { return "修改安排「\(plan.title)」" }
        var fields: [String] = []
        let payments = FixedFlowPayments(in: ledger)
        if old.title != plan.title { fields.append("名字：\(old.title) → \(plan.title)") }
        if old.iconSlug != plan.iconSlug { fields.append("图标") }
        if payments.amount(for: old) != payments.amount(for: plan) { fields.append("金额：\(Money.text(payments.amount(for: old))) → \(Money.text(payments.amount(for: plan)))") }
        if old.dueDate != plan.dueDate || old.frequency != plan.frequency || old.monthlyDay != plan.monthlyDay {
            fields.append("日期/频率：\(Dates.text(old.dueDate)) \(old.frequency.label) → \(Dates.text(plan.dueDate)) \(plan.frequency.label)")
        }
        if old.accountID != plan.accountID { fields.append("账户：\(old.accountID.map { ledger.accountName($0) } ?? "未指定") → \(plan.accountID.map { ledger.accountName($0) } ?? "未指定")") }
        if old.category != plan.category { fields.append("分类：\(Classification.displayCategory(old.category)) → \(Classification.displayCategory(plan.category))") }
        if old.installments != plan.installments { fields.append("共几期：\(old.installments.map(String.init) ?? "一直") → \(plan.installments.map(String.init) ?? "一直")") }
        if old.autoPay != plan.autoPay { fields.append("自动记：\(plan.autoPay ? "开" : "关")") }
        if old.estimated != plan.estimated { fields.append("金额会变：\(plan.estimated ? "开" : "关")") }
        if old.intoFixedSavings != plan.intoFixedSavings { fields.append("存着：\(plan.intoFixedSavings ? "开" : "关")") }
        return "修改安排「\(plan.title)」" + (fields.isEmpty ? "" : "，" + fields.joined(separator: "，"))
    }
}

/// What the fixed-flow editor collects for a new plan; `FixedFlows.newPlan` turns it into a `Plan`.
public struct FixedFlowDraft: Equatable, Sendable {
    public var title: String; public var amount: Int64; public var frequency: Frequency
    /// Monthly plans: the day of month chosen on the 1–31 grid. Other frequencies: ignored.
    public var monthlyDay: Int?
    /// The first date chosen on the calendar. Monthly plans use it only when `monthlyDay` is nil.
    public var firstDate: Date
    public var inflow: Bool; public var category: String; public var accountID: UUID?
    public var installments: Int?; public var autoPay: Bool; public var estimated: Bool; public var intoFixedSavings: Bool
    /// A manually picked brand icon; nil follows the name.
    public var iconSlug: String?

    public init(title: String, amount: Int64, frequency: Frequency, monthlyDay: Int? = nil, firstDate: Date, inflow: Bool = false,
                category: String = FixedFlows.defaultExpenseCategory, accountID: UUID? = nil, installments: Int? = nil,
                autoPay: Bool = false, estimated: Bool = false, intoFixedSavings: Bool = false, iconSlug: String? = nil) {
        self.title = title; self.amount = amount; self.frequency = frequency; self.monthlyDay = monthlyDay; self.firstDate = firstDate
        self.inflow = inflow; self.category = category; self.accountID = accountID; self.installments = installments
        self.autoPay = autoPay; self.estimated = estimated; self.intoFixedSavings = intoFixedSavings
        self.iconSlug = iconSlug
    }
}

extension FixedFlows {
    /// Category an empty expense form starts with (canvas C1-Plan).
    public static let defaultExpenseCategory = "其他支出"

    /// First occurrence of a monthly plan on `day`: this month while that day has not passed (today counts),
    /// otherwise next month. Days 29–31 land on the last day of a shorter month.
    public static func firstMonthlyDate(day: Int, now: Date) -> Date {
        let thisMonth = Payday.nominalDate(day: day, inMonthOf: now)
        return thisMonth >= Dates.day(now) ? thisMonth : Payday.nominalDate(day: day, inMonthOf: Dates.addMonths(1, to: now))
    }

    /// A new plan from the editor. Monthly plans always store `monthlyDay`, so 29–31 keep their day after a short month.
    /// A day picked on the 1–31 grid starts at `firstMonthlyDate`; a monthly plan given only a date starts on that date.
    /// Other frequencies step from the chosen first date.
    public static func newPlan(_ draft: FixedFlowDraft, now: Date = Dates.now) -> Plan {
        let monthlyDay = draft.frequency == .monthly ? min(max(1, draft.monthlyDay ?? Dates.calendar.component(.day, from: draft.firstDate)), 31) : nil
        let due = draft.frequency == .monthly && draft.monthlyDay != nil ? firstMonthlyDate(day: monthlyDay!, now: now) : Dates.day(draft.firstDate)
        var plan = Plan(title: draft.title, amount: draft.amount, dueDate: due, frequency: draft.frequency, inflow: draft.inflow,
                        category: draft.category, nature: draft.inflow ? .income : .expense, intoFixedSavings: draft.intoFixedSavings)
        plan.monthlyDay = monthlyDay; plan.iconSlug = draft.iconSlug.flatMap { $0.isEmpty ? nil : $0 }
        plan.accountID = draft.accountID; plan.installments = draft.installments
        plan.estimated = draft.estimated; plan.autoPay = draft.autoPay; plan.autoPaySince = draft.autoPay ? Dates.day(now) : nil
        plan.yearlyReserveSince = draft.frequency == .yearly ? Dates.day(now) : nil
        return plan
    }
}
