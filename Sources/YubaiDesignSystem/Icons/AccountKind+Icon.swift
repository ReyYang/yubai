import Foundation
import YubaiCore

extension AccountKind {
    public var icon: DS.Icon {
        switch self {
        case .bank: .acctDebit
        case .credit: .acctCredit
        case .investment: .acctInvest
        case .cash: .acctCash
        case .receivable: .acctReceivable
        }
    }
}
