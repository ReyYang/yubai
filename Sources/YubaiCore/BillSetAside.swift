import Foundation

/// The part of a later quarterly, half-yearly or yearly payment that is already spoken for.
public struct BillSetAside: Equatable, Identifiable, Sendable {
    /// Same identity as the `Occurrence` it is kept for.
    public var id: String
    public var title: String
    public var due: Date
    /// The whole payment, and how much of it is held out of 还能花 by the current period.
    public var total: Int64
    public var reserved: Int64
    public var planID: UUID?
    public var rentID: UUID?
}

/// A payment that comes round less often than the pay is spread over the periods before it: a ¥9,000 quarterly
/// rent holds ¥3,000 in the period after the last payment, ¥6,000 in the next, and is owed in full (还要付) in the
/// period it falls due. 还能花 reads the balance, so each period gives up one share and no share is taken twice.
///
/// Nothing about the amounts is stored. They are worked out from the schedule, the recorded payments and the current
/// period, so paying early, skipping, stopping or deleting an arrangement frees the money by itself. Only
/// `reserveSince` is kept: the day the app started holding money for it. Periods before that day are not made up in
/// one go; what is still needed is split evenly over the periods left.
public enum BillSetAsides {
    static func spreads(_ plan: Plan) -> Bool {
        !plan.inflow && plan.nature != .repayment && months(plan.frequency) > 0
    }

    /// Months between payments for the frequencies that are spread; 0 for the rest.
    static func months(_ frequency: Frequency) -> Int {
        switch frequency {
        case .quarterly: 3
        case .halfYearly: 6
        case .yearly: 12
        case .once, .weekly, .fortnightly, .monthly: 0
        }
    }

    /// Writes down the start day of every arrangement that has none: a new or resumed one, one whose frequency
    /// changed, and those stored before the app spread payments, so updating never drops 还能花 by the shares of
    /// periods already gone. Runs with the period close, on launch and at midnight.
    static func start(in ledger: inout Ledger, now: Date) {
        let today = Dates.day(now)
        for index in ledger.plans.indices where ledger.plans[index].reserveSince == nil && spreads(ledger.plans[index]) {
            ledger.plans[index].reserveSince = today
        }
        for index in ledger.rents.indices where ledger.rents[index].reserveSince == nil && ledger.rents[index].monthsPerPayment > 1 {
            ledger.rents[index].reserveSince = today
        }
    }

    public static func rows(in ledger: Ledger, now: Date) -> [BillSetAside] {
        rows(in: ledger, now: now, cycle: Finance.cycleInfo(in: ledger, now: now))
    }

    static func rows(in ledger: Ledger, now: Date, cycle: Finance.CycleInfo) -> [BillSetAside] {
        let plans = ledger.plans.filter { $0.active && $0.deletedAt == nil && spreads($0) }
        let rents = ledger.rents.filter { $0.active && $0.monthsPerPayment > 1 }
        guard !plans.isEmpty || !rents.isEmpty else { return [] }
        var periods = PayPeriods(in: ledger, now: now, cycle: cycle)
        let payments = FixedFlowPayments(in: ledger, now: now)
        var result: [BillSetAside] = []
        for plan in plans {
            let count = periods.count(inMonths: months(plan.frequency))
            guard let limit = periods.reach(count) else { continue }
            for item in plan.schedule(through: limit) where Dates.day(item.date) > cycle.end {
                let remaining = payments.remaining(for: plan, on: item.date)
                guard remaining > 0 else { continue }
                let total = max(remaining, payments.amount(for: plan))
                let reserved = periods.share(of: total, due: item.date, count: count, since: plan.reserveSince) - (total - remaining)
                guard reserved > 0 else { continue }
                result.append(BillSetAside(id: "\(plan.id)-\(item.date.timeIntervalSince1970)", title: plan.title, due: item.date,
                                           total: total, reserved: reserved, planID: plan.id))
            }
        }
        // The payer owes the whole rent. What the others pay back each month raises the balance when it arrives.
        for rent in rents {
            let count = periods.count(inMonths: rent.monthsPerPayment)
            guard let limit = periods.reach(count) else { continue }
            let total = rent.monthlyTotal * Int64(rent.monthsPerPayment)
            for index in 0..<240 {
                let due = Dates.addMonths(index * rent.monthsPerPayment, to: rent.nextDueDate), day = Dates.day(due)
                if due > limit || rent.endDate.map({ day > Dates.day($0) }) == true { break }
                let paid = payments.rentPaid[FixedFlowPaymentKey(id: rent.id, day: day), default: 0]
                guard day > cycle.end, paid < total else { continue }
                let reserved = periods.share(of: total, due: due, count: count, since: rent.reserveSince) - paid
                guard reserved > 0 else { continue }
                result.append(BillSetAside(id: "rent-\(rent.id)-\(due.timeIntervalSince1970)", title: rent.title, due: due,
                                           total: total, reserved: reserved, rentID: rent.id))
            }
        }
        return result.sorted { $0.due == $1.due ? $0.id < $1.id : $0.due < $1.due }
    }
}

/// Pay periods around the current one, by the salary's schedule. An early, late or weekend-shifted payday moves a
/// boundary by days, never the number of periods left before a payment, so the last share always completes it.
private struct PayPeriods {
    private let today: Date
    private let perYear: Int
    /// First day of the next period: the payday that ends the current one, or the one already due while pay is late.
    private let next: Date
    /// First day of the period `offset` paydays after `next` (0 is `next` as scheduled).
    private let scheduled: (Int) -> Date
    private var later: [Date]

    init(in ledger: Ledger, now: Date, cycle: Finance.CycleInfo) {
        today = Dates.day(now)
        let shifts = ledger.preferences.shiftsWeekendPayday
        if ledger.cycleAnchor != .calendarMonth, let plan = Finance.anchorPlan(in: ledger, now: now) {
            perYear = switch plan.frequency {
            case .weekly: 52
            case .fortnightly: 26
            case .monthly, .once: 12
            case .quarterly: 4
            case .halfYearly: 2
            case .yearly: 1
            }
            let arrival: (Int) -> Date = { index in
                let day = Dates.day(plan.scheduledDate(at: index))
                return shifts && plan.frequency == .monthly ? CycleStart.shifted(day) : day
            }
            let next = cycle.lateSince.map { shifts && plan.frequency == .monthly ? CycleStart.shifted($0) : Dates.day($0) }
                ?? Dates.addDays(1, to: Dates.day(cycle.end))
            // The scheduled payday closest to the real one, so an early or moved pay still counts as that one.
            let days = Dates.calendar.dateComponents([.day], from: Dates.day(plan.dueDate), to: next).day ?? 0
            let guess = Int((Double(days * perYear) / 365.25).rounded())
            let base = (guess - 1...guess + 1).min {
                abs(arrival($0).timeIntervalSince(next)) < abs(arrival($1).timeIntervalSince(next))
            } ?? guess
            self.next = next
            scheduled = { arrival(base + $0) }
        } else {
            perYear = 12
            let next = Dates.addDays(1, to: Dates.day(cycle.end))
            let chosen = ledger.cycleAnchor == .payday ? ledger.preferences.cycleStartDay : nil
            let start: (Int) -> Date = { CycleStart.payday(day: chosen ?? 1, inMonthOf: Dates.addMonths($0, to: next), weekendShift: shifts && chosen != nil) }
            // A weekend start on the 1st or 2nd moves into the month before.
            let base = (-1...1).min { abs(start($0).timeIntervalSince(next)) < abs(start($1).timeIntervalSince(next)) } ?? 0
            self.next = next
            scheduled = { start(base + $0) }
        }
        later = [next]
    }

    func count(inMonths months: Int) -> Int { months * perYear / 12 }

    /// The last instant whose payments already hold a share; nil when payments come no less often than the pay.
    mutating func reach(_ count: Int) -> Date? {
        guard count > 1 else { return nil }
        while later.count < count { later.append(scheduled(later.count)) }
        return later[count - 1].addingTimeInterval(-0.001)
    }

    /// How much of `total` should be held by the current period. Call `reach(count)` first.
    func share(of total: Int64, due: Date, count: Int, since: Date?) -> Int64 {
        let left = later.filter { $0 <= due }.count
        // Full schedule: one share per period of the interval, the last one in the period it falls due.
        let started = since ?? today
        guard left > 0, left < count, started <= today else { return 0 }
        // Periods from the one it started in through the current one.
        let held = (1..<count - left).first { started >= scheduled(-$0) } ?? count - left
        return total * Int64(held) / Int64(held + left)
    }
}
