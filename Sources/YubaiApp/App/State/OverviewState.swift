import Foundation
import Observation
import YubaiCore

/// 全景页：分段、周期、自选范围、周期弹层和账户估值弹层。只由全景页和 AppStore 改。
@MainActor @Observable final class OverviewState {
    var segment: OverviewSegment = .review
    var period: OverviewPeriodSelection = .current
    var customRange: ClosedRange<Date>?
    var reviewPeriodSheet: OverviewPeriodSelection?
    /// Bumped on each open, so a closing picker's late callback never dismisses the one opened after it.
    var reviewPeriodOpening = 0
    var accountValuationTarget: AccountValuationTarget?
    var accountValuationInitial: Int64?

    func applyPeriod(_ selection: OverviewPeriodSelection) {
        period = selection
        if case let .custom(start, end) = selection { customRange = start...end }
    }
    /// The account the valuation sheet is for, while it still exists and matches the target.
    func accountBeingValued(in accounts: [Account]) -> Account? {
        guard let target = accountValuationTarget else { return nil }
        return accounts.first { $0.id == target.accountID && !$0.archived && ($0.kind == .investment) == target.isInvestment }
    }
    func reset() {
        segment = .review; period = .current; customRange = nil
        reviewPeriodSheet = nil; accountValuationTarget = nil; accountValuationInitial = nil
    }
}
