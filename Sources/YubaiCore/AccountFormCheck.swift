import Foundation

/// 添加账户 / 编辑账户: the first row, top to bottom, that would stop the save, and why.
/// The same rules `Accounts.add` and `Accounts.update` enforce, so the form can point at the row
/// before the write fails.
public enum AccountFormCheck {
    public enum Field: Equatable, Sendable { case name, balance }

    public struct Problem: Equatable, Sendable {
        public let field: Field
        public let message: String
    }

    /// `excluding` is the account being edited, so keeping its own name is fine.
    public static func nameProblem(_ name: String, excluding id: UUID? = nil, in ledger: Ledger) -> Problem? {
        nameProblem(name, among: takenNames(excluding: id, in: ledger))
    }

    /// Names an account can't take: those of the other accounts still in use. Archived accounts
    /// and the hidden 借出待收 ones keep their names on old entries but free them for reuse;
    /// entries point at accounts by id, so two accounts sharing a name never mix.
    public static func takenNames(excluding id: UUID? = nil, in ledger: Ledger) -> [String] {
        ledger.visibleAccounts.filter { !$0.archived && $0.id != id }.map(\.name)
    }

    /// The same rule against names that are not in a ledger yet (首次打开's picked accounts).
    public static func nameProblem(_ name: String, among names: [String]) -> Problem? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, names.contains(clean) else { return nil }
        return Problem(field: .name, message: "已有同名账户")
    }

    public static func balanceProblem(_ balance: Int64) -> Problem? {
        abs(balance) <= Money.limit ? nil : Problem(field: .balance, message: "金额超出范围")
    }

    /// Name first, then balance: only the topmost problem is shown at a time.
    public static func firstProblem(name: String, balance: Int64, excluding id: UUID? = nil, in ledger: Ledger) -> Problem? {
        nameProblem(name, excluding: id, in: ledger) ?? balanceProblem(balance)
    }
}
