import XCTest
@testable import YubaiCore

/// AGENTS.md「录入的信息要看得见」: every stored field of the user-entered models has a row in docs/FIELD-DISPLAY.md
/// saying where it shows or why it does not. One principle, one test: a new field fails here until someone decides.
final class FieldDisplayMatrixTests: XCTestCase {
    func testEveryStoredFieldHasADisplayDecision() throws {
        let account = UUID()
        let models: [(String, Any)] = [
            ("Entry", Entry(amount: 1, accountID: account, title: "x")),
            ("RecoveryParticipant", RecoveryParticipant(name: "x", amount: 1)),
            ("Account", Account(name: "x")),
            ("Plan", Plan(title: "x", amount: 1, dueDate: Dates.now)),
            ("Category", Category("x")),
            ("SpendingPart", SpendingPart(name: "x")),
            ("WishItem", WishItem(title: "x", amount: 1)),
            ("Goal", Goal(title: "x", target: 1)),
            ("Rent", Rent(monthlyTotal: 1, personalShare: 1, startDate: Dates.now, nextDueDate: Dates.now)),
            ("Ledger", Ledger()),
        ]
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let rows = try Self.rows(in: String(contentsOf: root.appendingPathComponent("docs/FIELD-DISPLAY.md"), encoding: .utf8))
        var problems: [String] = []
        for (type, value) in models {
            let fields = Mirror(reflecting: value).children.compactMap(\.label)
            let documented = rows[type] ?? [:]
            for field in fields {
                guard let decision = documented[field] else { problems.append("\(type).\(field)：表里没有这一行"); continue }
                if !decision { problems.append("\(type).\(field)：「显示在」和「不显示的理由」都空着") }
            }
            for field in Set(documented.keys).subtracting(fields) { problems.append("\(type).\(field)：字段已不存在，删掉这一行") }
        }
        XCTAssert(problems.isEmpty, "docs/FIELD-DISPLAY.md 需要更新：\n" + problems.sorted().joined(separator: "\n"))
    }

    /// The same principle on screen: a bill is named by the most specific thing entered (用途 > 小类 > 大类), and one
    /// with its own words keeps the subcategory beside the name.
    func testBillsShowTheMostSpecificThingEntered() throws {
        var ledger = Ledger(); ledger.accounts = [Account(name: "招行")]; ledger.categories.append(Category("猫猫"))
        let account = ledger.accounts[0].id
        func save(_ purpose: String, sub: String?, category: String = "餐饮") throws -> Entry {
            let change = try EntrySaveMapper.makeChange(EntrySaveInput(type: .expense, amountCents: 4_200, purpose: purpose, category: category,
                                                                       subcategory: sub, accountID: account, date: Dates.now), in: ledger)
            try change.apply(to: &ledger)
            return ledger.entries.last!
        }
        let lunch = try save("", sub: "午餐")
        XCTAssertEqual(lunch.specificName(), "午餐")
        XCTAssertNil(lunch.subcategoryBesideName())
        let team = try save("和同事吃饭", sub: "午餐")
        XCTAssertEqual(team.specificName(), "和同事吃饭")
        XCTAssertEqual(team.subcategoryBesideName(), "午餐")
        XCTAssertEqual(try save("", sub: nil).specificName(), "餐饮")
        // Editing a bill without words of its own: 用途 stays empty, and a new category renames it.
        let cat = try save("", sub: nil, category: "猫猫")
        XCTAssertEqual(cat.specificName(), "猫猫")
        var edit = EntrySaveInput(type: .expense, amountCents: 4_200, purpose: cat.ownTitle ?? "", category: "交通",
                                  accountID: account, date: cat.date)
        edit.preserveTime = true
        try EntrySaveMapper.edit(cat.id, input: edit, in: &ledger, now: Dates.now)
        let edited = ledger.entries.first { $0.id == cat.id }!
        XCTAssertNil(edited.purpose)
        XCTAssertEqual(edited.specificName(), "交通")
    }

    /// Type → field → whether the row has a decision. A section heading names its types in backticks; a row's first cell
    /// is `field`, or `Type.field` in a section shared by several types.
    private static func rows(in document: String) throws -> [String: [String: Bool]] {
        let code = try NSRegularExpression(pattern: "`([A-Za-z]+)(?:\\.([A-Za-z]+))?`")
        func names(_ text: String) -> [(String, String?)] {
            code.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
                let first = String(text[Range(match.range(at: 1), in: text)!])
                let second = Range(match.range(at: 2), in: text).map { String(text[$0]) }
                return (first, second)
            }
        }
        var result: [String: [String: Bool]] = [:]
        var section: [String] = []
        for line in document.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if line.hasPrefix("## ") { section = names(line).map(\.0); continue }
            guard line.hasPrefix("| `") else { continue }
            let cells = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count >= 5, let name = names(cells[1]).first else { continue }
            let (type, field) = name.1.map { (name.0, $0) } ?? (section.first ?? "", name.0)
            result[type, default: [:]][field] = !cells[3].isEmpty || !cells[4].isEmpty
        }
        return result
    }
}
