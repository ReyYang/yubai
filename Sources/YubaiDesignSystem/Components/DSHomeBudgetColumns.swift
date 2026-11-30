import SwiftUI

public struct DSHomeBudgetColumns: View {
    public let budgets: [DSBudget]
    public var onBudget: (() -> Void)?

    public var body: some View {
        if !budgets.isEmpty {
            HStack(spacing: DS.Space.s12) {
                ForEach(budgets.prefix(DSLayout.heroBudgets)) { budget in
                    if let onBudget {
                        Button(action: onBudget) { budgetColumn(budget) }.dsPressStyle()
                    } else { budgetColumn(budget) }
                }
            }.padding(.top, DS.Space.s12)
        }
    }

    private func budgetColumn(_ budget: DSBudget) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s4) {
            Text(budget.name).dsText(DS.Font.tCaption).lineLimit(1)
                .foregroundStyle(budget.isWarning ? DS.Color.warnInk : DS.Color.ink3)
            HStack(spacing: DS.Space.s4) {
                if budget.overspent { Text("超").dsText(HomeSpec.tinyStrong) }
                Text(budget.remaining).dsText(HomeSpec.headerNumber).lineLimit(1)
                    .minimumScaleFactor(HomeSpec.numberMinimumScale)
            }.foregroundStyle(budget.isWarning ? DS.Color.warnInk : DS.Color.ink)
            DSProgress(fraction: budget.usedFraction, warning: budget.isWarning, accent: true, height: DS.Size.barMini)
        }.dsFillWidth().accessibilityElement(children: .combine)
    }
    public init(budgets: [DSBudget], onBudget: (() -> Void)? = nil) {
        self.budgets = budgets
        self.onBudget = onBudget
    }
}
