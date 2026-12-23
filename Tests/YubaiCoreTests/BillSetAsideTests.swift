import XCTest
@testable import YubaiCore

/// A payment that comes round less often than the pay is spread over the periods before it, and never taken twice.
final class BillSetAsideTests: XCTestCase {
    private func d(_ value: String) -> Date { Dates.parse(value)! }
    private let cash: Int64 = 5_000_000

    /// Pay on the 15th; the ¥9,000 quarterly rent was last paid on 12-16 and is next due on 03-16.
    private func ledger(payday: Int = 15, since: String? = "2026-12-20") -> Ledger {
        var value = Ledger()
        value.accounts = [Account(name: "工资卡", balance: cash, at: d("2026-12-01"))]
        value.fixedSavings = 0; value.cycleAnchor = .payday
        value.plans = [Plan(title: "工资", amount: 1_000_000, dueDate: Payday.nominalDate(day: payday, inMonthOf: d("2026-11-01")),
                            frequency: .monthly, inflow: true, category: "工资", nature: .income),
                       rent(due: "2027-03-16", since: since)]
        value.plans[0].monthlyDay = payday
        return value
    }
    private func rent(due: String, _ frequency: Frequency = .quarterly, amount: Int64 = 900_000, since: String?) -> Plan {
        var plan = Plan(title: "房租", amount: amount, dueDate: d(due), frequency: frequency, category: "居住")
        plan.reserveSince = since.map { d($0) }
        return plan
    }
    private func spendable(_ value: Ledger, _ day: String) -> SpendableBreakdown { Finance.spendableBreakdown(value, now: d(day + " 12:00")) }
    private func pay(_ occurrence: String, on day: String, amount: Int64 = 900_000, in value: inout Ledger) {
        var entry = Entry(date: d(day + " 09:00"), amount: amount, accountID: value.accounts[0].id, title: "房租", category: "居住")
        entry.planID = value.plans[1].id; entry.occurrence = d(occurrence)
        value.entries.append(entry)
    }

    func testEachPeriodGivesUpOneShareAndTheDuePeriodOwesTheWholeOnce() {
        var value = ledger()
        // Just paid: nothing is held for the next one yet.
        XCTAssertEqual(spendable(value, "2026-12-23").rawR, cash)
        XCTAssertEqual(spendable(value, "2027-01-20").rawR, cash - 300_000)
        let second = spendable(value, "2027-02-20")
        XCTAssertEqual(second.rawR, cash - 600_000)
        XCTAssertEqual(second.rows.map(\.kind), [.balance, .setAside])
        XCTAssertEqual(second.rows[1].title, "留给房租")
        XCTAssertEqual(second.rows.reduce(0) { $0 + $1.amount }, second.rawR)
        let due = spendable(value, "2027-03-15")
        XCTAssertEqual(due.setAside, 0); XCTAssertEqual(due.billsRest, 900_000)
        XCTAssertEqual(due.rawR, cash - 900_000)
        pay("2027-03-16", on: "2027-03-16", in: &value)
        XCTAssertEqual(spendable(value, "2027-03-20").rawR, cash - 900_000)
        XCTAssertEqual(spendable(value, "2027-04-20").rawR, cash - 1_200_000)
    }

    /// Whatever the due day, the payday and the weekend rule: what is held only grows, is complete when the bill is
    /// due, and no period gives up more than one share beyond an even split.
    func testSharesNeverJumpWhateverTheDatesAre() {
        for frequency in [Frequency.quarterly, .halfYearly, .yearly] {
            for payday in [1, 15, 31] {
                for (index, due) in ["2028-01-01", "2028-01-14", "2028-01-15", "2028-02-29"].enumerated() {
                    var value = ledger(payday: payday)
                    value.preferences.paydayWeekendShift = index % 2 == 1
                    let count = Int64(BillSetAsides.months(frequency)), total: Int64 = 1_000_001
                    value.plans[1] = rent(due: due, frequency, amount: total, since: "2026-01-01")
                    let last = d(due + " 12:00")
                    var held: Int64 = 0, day = Dates.addDays(-7 * 57, to: last)
                    while day <= last {
                        // The next occurrence may already hold its first share; this follows one payment only.
                        let now = Finance.spendableBreakdown(value, now: day)
                        let next = now.billsRest + (now.rows.last { $0.kind == .setAside }?.setAsides.first { $0.due == d(due) }?.reserved ?? 0)
                        XCTAssertGreaterThanOrEqual(next, held, "\(frequency) \(payday) \(due) \(day)")
                        XCTAssertLessThanOrEqual(next - held, 2 * (total / count + 1), "\(frequency) \(payday) \(due) \(day)")
                        held = next; day = Dates.addDays(7, to: day)
                    }
                    XCTAssertEqual(held, total)
                }
            }
        }
    }

    func testAnArrangementStartedMidwaySplitsWhatIsNeededOverThePeriodsLeft() {
        // First seen in February: one share now, one when it is due. Not the two thirds an old one would hold.
        var value = ledger(since: nil)
        XCTAssertEqual(spendable(value, "2027-02-20").setAside, 450_000)
        Savings.closeCycles(&value, now: d("2027-01-20 12:00"))
        XCTAssertEqual(value.plans[1].reserveSince, d("2027-01-20")); XCTAssertNil(value.plans[0].reserveSince)
        XCTAssertEqual(spendable(value, "2027-01-20").setAside, 300_000)
        XCTAssertEqual(spendable(value, "2027-02-20").setAside, 600_000)
        // A look back at the days before the app held anything stays as it was.
        XCTAssertEqual(spendable(value, "2027-01-16").setAside, 0)
        let started = value
        Savings.closeCycles(&value, now: d("2027-01-21 12:00"))
        XCTAssertEqual(value.plans, started.plans)
    }

    func testPayingEarlyPartlyLateOrChangingTheBillNeverCountsMoneyTwice() throws {
        let base = ledger(), day = "2027-02-20"
        var early = base; pay("2027-03-16", on: day, in: &early)
        XCTAssertEqual(spendable(early, day).rawR, cash - 900_000); XCTAssertEqual(spendable(early, day).setAside, 0)
        var part = base; pay("2027-03-16", on: day, amount: 100_000, in: &part)
        XCTAssertEqual(spendable(part, day).rawR, cash - 600_000); XCTAssertEqual(spendable(part, day).setAside, 500_000)
        // Paid less and called settled: the rest is free again.
        part.plans[1].settledOccurrences = [d("2027-03-16")]
        XCTAssertEqual(spendable(part, day).rawR, cash - 100_000)
        // Unpaid past its period: still owed in full, and the next one starts on its own.
        let late = spendable(base, "2027-04-20")
        XCTAssertEqual(late.billsRest, 900_000); XCTAssertEqual(late.setAside, 300_000)
        var dearer = base; dearer.plans[1].amount = 1_200_000
        XCTAssertEqual(spendable(dearer, day).setAside, 800_000)
        var skipped = base; skipped.plans[1].skippedOccurrences = [d("2027-03-16")]
        XCTAssertEqual(spendable(skipped, day).setAside, 0)

        var stopped = base
        try FixedFlows.stop(planID: base.plans[1].id, in: base, now: d(day)).apply(to: &stopped)
        XCTAssertEqual(spendable(stopped, day).rawR, cash)
        var deleted = stopped
        try FixedFlows.delete(planID: base.plans[1].id, in: stopped, now: d(day)).apply(to: &deleted)
        XCTAssertEqual(spendable(deleted, day).rawR, cash)
        // Nothing was held while it was stopped, so a resumed one starts over.
        try FixedFlows.resume(id: base.plans[1].id, in: stopped, now: d(day)).apply(to: &stopped)
        XCTAssertEqual(spendable(stopped, day).setAside, 450_000)
    }

    func testALateOrEarlySalaryDoesNotMoveTheShares() {
        var value = ledger(); value.paydayConfirmSince = d("2027-01-15")
        func receive(_ occurrence: String, on day: String) {
            var entry = Entry(date: d(day + " 09:00"), amount: 1, nature: .income, accountID: value.accounts[0].id, title: "工资", category: "工资")
            entry.planID = value.plans[0].id; entry.occurrence = d(occurrence); value.entries.append(entry)
        }
        // Not paid yet on the 18th: still the old period, which holds nothing.
        XCTAssertEqual(spendable(value, "2027-01-18").setAside, 0)
        receive("2027-01-15", on: "2027-01-19")
        XCTAssertEqual(spendable(value, "2027-01-20").setAside, 300_000)
        receive("2027-02-15", on: "2027-02-12")
        XCTAssertEqual(spendable(value, "2027-02-11").setAside, 300_000)
        XCTAssertEqual(spendable(value, "2027-02-12").setAside, 600_000)
    }

    func testOnlyPaymentsRarerThanThePayAreSpread() {
        var value = ledger()
        value.plans[1] = rent(due: "2027-03-16", .monthly, since: nil)
        XCTAssertEqual(spendable(value, "2027-01-10").setAside, 0)
        value.plans[1] = rent(due: "2027-03-16", .once, since: nil)
        XCTAssertEqual(spendable(value, "2027-02-20").setAside, 0)
        // Card repayments are already counted as debt.
        value.plans[1] = rent(due: "2027-03-16", since: "2026-12-20"); value.plans[1].nature = .repayment
        XCTAssertEqual(spendable(value, "2027-02-20").setAside, 0)
    }

    func testASharedRentHoldsTheWholePaymentAndReceiptsFillTheBalance() {
        var value = ledger(); value.plans.removeLast()
        var rent = Rent(monthlyTotal: 300_000, personalShare: 150_000, startDate: d("2026-12-16"), nextDueDate: d("2027-03-16"))
        rent.reserveSince = d("2026-12-20"); value.rents = [rent]
        XCTAssertEqual(spendable(value, "2027-01-20").rawR, cash - 300_000)
        var share = Entry(date: d("2027-01-18"), amount: 150_000, nature: .contribution, accountID: value.accounts[0].id, title: "分摊")
        share.rentID = rent.id; share.rentPeriod = d("2027-01-01"); value.entries = [share]
        XCTAssertEqual(spendable(value, "2027-01-20").rawR, cash - 150_000)
        XCTAssertEqual(spendable(value, "2027-03-20").billsRest, 900_000)
    }

    /// Held money is still in the account: it lowers 还能花 and nothing else.
    func testHeldMoneyLeavesSavingClosingAndDueBillWarningsAlone() throws {
        var value = ledger(); value.accounts[0].anchorBalance = 700_000
        value.savingRule = .fixed(200_000); value.fixedSavings = 300_000
        var spread = value, plain = value; plain.plans.removeLast()
        XCTAssertEqual(spendable(spread, "2027-02-20").rawR, -400_000)
        XCTAssertEqual(spendable(spread, "2027-02-20").savingCovered, 200_000)
        for index in 0...1 {
            var closing = index == 0 ? spread : plain
            Savings.closeCycles(&closing, now: d("2027-02-15 12:00"))
            if index == 0 { spread = closing } else { plain = closing }
        }
        XCTAssertEqual(spread.fixedSavings, plain.fixedSavings)
        XCTAssertEqual(spread.savingHistory.last?.saved, 200_000)
        XCTAssertNil(spread.savingHistory.last?.shortfall)
        // The part held for the rent is not offered as money left over.
        XCTAssertEqual(plain.savingHistory.last?.unspent, 200_000)
        XCTAssertEqual(spread.savingHistory.last?.unspent, 0)

        // A phone bill due this period is payable: no 钱不够 because of a rent two periods away.
        var bill = Plan(title: "话费", amount: 10_000, dueDate: d("2027-02-25")); bill.accountID = value.accounts[0].id
        value.plans.append(bill)
        XCTAssertFalse(ButlerCards.detect(value, now: d("2027-02-20 12:00")).contains { $0.kind == .shortfall })
        XCTAssertEqual(PurchaseBounds.compute(ledger: value, amount: 10_000, title: "书", now: d("2027-02-20 12:00")).allowedVerdicts, [.wait, .skip])
    }
}
