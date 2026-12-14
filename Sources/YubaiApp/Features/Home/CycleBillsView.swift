import SwiftUI
import YubaiCore
import YubaiDesignSystem

struct CycleBillsView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let formula = store.ledger.formula
        let ledger = store.ledger.current, now = store.ledger.financialNow
        let incomes = cycleIncomes(formula: formula, ledger: ledger, now: now)
        Page(topPadding: YubaiSpace.space8) {
            Text(NowFormat.monthDay(formula.cycleStart) + " – " + NowFormat.monthDay(formula.cycleEnd))
                .yubaiFont(YubaiFont.callout).foregroundStyle(YubaiColor.labelSecondary)
            CardRows(formula.bills) { row in BillCalendarRow(row: row, includesDate: true) }
            if !incomes.isEmpty {
                Text("固定收入").yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary)
                    .padding(.top, YubaiSpace.space8)
                CardRows(incomes) { row in BillCalendarRow(row: row, includesDate: true) }
            }
        }.navigationTitle("固定收支").yubaiNavigation().accessibilityIdentifier("cycleBillsPage")
    }

    private func cycleIncomes(formula: SpendableBreakdown, ledger: Ledger, now: Date) -> [FixedFlowOccurrence] {
        var rows: [FixedFlowOccurrence] = []
        var cursor = Dates.calendar.dateInterval(of: .month, for: formula.cycleStart)!.start
        let end = Dates.addDays(1, to: formula.cycleEnd)
        while cursor < end {
            rows += FixedFlows.month(containing: cursor, in: ledger, asOf: now).occurrences.filter {
                $0.inflow && $0.date >= formula.cycleStart && $0.date < end
            }
            cursor = Dates.addMonths(1, to: cursor)
        }
        return rows.sorted { ($0.state == .paid) != ($1.state == .paid) ? $0.state != .paid : $0.date < $1.date }
    }
}
