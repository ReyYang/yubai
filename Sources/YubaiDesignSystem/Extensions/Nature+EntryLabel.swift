import Foundation
import YubaiCore

extension Nature {
    public var entryLabel: String { self == .refund ? "退款" : paired ? "转账" : (inflow ? "收入" : "支出") }
}
