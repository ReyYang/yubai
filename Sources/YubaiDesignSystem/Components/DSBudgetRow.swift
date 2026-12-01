import SwiftUI

public struct DSBudget: Identifiable {
    public let id: String
    public let name: String
    public let total: String
    public let remaining: String
    public let usedFraction: Double
    public var overspent = false
    public var isWarning: Bool { usedFraction >= DSInteraction.warningFraction }
    var usedText: String { min(1, usedFraction).formatted(.percent.precision(.fractionLength(0))) }
    var displayRemaining: String { overspent ? "超 " + remaining : remaining }
    public init(id: String, name: String, total: String, remaining: String, usedFraction: Double, overspent: Bool = false) {
        self.id = id
        self.name = name
        self.total = total
        self.remaining = remaining
        self.usedFraction = usedFraction
        self.overspent = overspent
    }
}

struct DSProgress: View {
    public let fraction: Double
    public var warning = false
    public var amber = false
    public var accent = false
    public var height = DS.Size.barCalm
    public var body: some View {
        GeometryReader { geometry in
            Capsule(style: .continuous).fill(amber ? DS.Color.warnTrack : DS.Color.track)
                .overlay(alignment: .leading) {
                    Capsule(style: .continuous).fill(warning ? DS.Color.warn : accent ? DS.Color.accent : DS.Color.fillCalm)
                        .frame(width: geometry.size.width * CGFloat(min(1, max(0, fraction))))
                }
        }.frame(height: height).clipShape(Capsule(style: .continuous)).accessibilityHidden(true)
    }
}

public struct DSBudgetRow: View {
    public let budget: DSBudget
    public var body: some View {
        if budget.isWarning { DSAmberTile(budget: budget) }
        else {
            VStack(spacing: DS.Space.s8) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s4) {
                    Text(budget.name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2)
                    Text("/ \(budget.total)").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                    Spacer(minLength: DS.Space.s8)
                    Text(budget.displayRemaining).dsText(DS.Font.nSpineLg).foregroundStyle(DS.Color.ink)
                }
                DSProgress(fraction: budget.usedFraction)
            }.padding(.vertical, DS.Space.s8).frame(minHeight: HomeSpec.budgetRow).dsFillWidth()
                .accessibilityElement(children: .combine)
        }
    }
    public init(budget: DSBudget) {
        self.budget = budget
    }
}

public struct DSAmberTile: View {
    public let budget: DSBudget
    public var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s4) {
                Text(budget.name).dsText(DS.Font.tBody).fontWeight(.semibold)
                Spacer(minLength: 0)
                Text("已用 \(budget.usedText)").dsText(DS.Font.tCaption)
            }.foregroundStyle(DS.Color.warnInk)
            Text(budget.displayRemaining).dsText(DS.Font.nTile).foregroundStyle(budget.overspent ? DS.Color.warnInk : DS.Color.ink)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
            Text("/ \(budget.total)").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
            DSProgress(fraction: budget.usedFraction, warning: true, amber: true,
                       height: DS.Size.barAmber)
        }.dsFillWidth()
            .dsSurface(DS.Color.warnSoft, radius: DS.Radius.m,
                       padding: EdgeInsets(top: DS.Space.s12, leading: DS.Space.s16, bottom: DS.Space.s12, trailing: DS.Space.s16))
            .accessibilityElement(children: .combine)
    }
    public init(budget: DSBudget) {
        self.budget = budget
    }
}
