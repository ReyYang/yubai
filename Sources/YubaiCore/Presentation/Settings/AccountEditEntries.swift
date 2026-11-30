import Foundation

/// 编辑账户: name and type, a credit card's limit and days, then the balance.
public enum AccountEditEntries {
    public struct Input: Equatable, Sendable {
        public var accountID: UUID
        public var name: String
        /// 储蓄卡, 信用卡, … as the app names the account's type.
        public var typeTitle: String
        public var kind: AccountKind
        public var creditLimit: Int64
        public var statementDay: Int?
        public var paymentDay: Int?
        public var balance: Int64
        public var hideAmounts: Bool
        public init(accountID: UUID, name: String, typeTitle: String, kind: AccountKind, creditLimit: Int64,
                    statementDay: Int?, paymentDay: Int?, balance: Int64, hideAmounts: Bool) {
            self.accountID = accountID; self.name = name; self.typeTitle = typeTitle; self.kind = kind
            self.creditLimit = creditLimit; self.statementDay = statementDay; self.paymentDay = paymentDay
            self.balance = balance; self.hideAmounts = hideAmounts
        }
    }

    public static func entries(_ input: Input) -> [SettingsSection] {
        let id = input.accountID, hidden = input.hideAmounts
        var sections = [SettingsSection(id: "identity", rows: [
            SettingsEntry(id: "editAccountName", icon: nil, title: "名称", accessory: .link(input.name), action: .sheet(.accountName(id))),
            SettingsEntry(id: "editAccountType", icon: nil, title: "类型", accessory: .link(input.typeTitle), action: .sheet(.accountType(id))),
        ])]
        if input.kind == .credit {
            sections.append(SettingsSection(id: "credit", rows: [
                SettingsEntry(id: "editAccountLimit", icon: nil, title: "额度", accessory: .link(SettingsFormat.money(input.creditLimit, hidden: hidden)),
                            action: .sheet(.accountLimit(id))),
                SettingsEntry(id: "editAccountStatement", icon: nil, title: "账单日", accessory: .link(input.statementDay.map { "每月 \($0) 日" } ?? "未设"),
                            action: .sheet(.accountDay(id, statement: true))),
                SettingsEntry(id: "editAccountPayment", icon: nil, title: "还款日", accessory: .link(input.paymentDay.map { "每月 \($0) 日" } ?? "未设"),
                            action: .sheet(.accountDay(id, statement: false))),
            ]))
        }
        let investment = input.kind == .investment
        sections.append(SettingsSection(id: "value", rows: [
            SettingsEntry(id: "editAccountBalance", icon: nil, title: investment ? "现值" : "余额",
                        accessory: .link(SettingsFormat.signedMoney(input.balance, hidden: hidden)), emphasizedValue: true,
                        action: .valueAccount(id, investment: investment)),
        ]))
        return sections
    }
}
