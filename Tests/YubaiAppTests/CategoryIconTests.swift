import XCTest
import YubaiCore
import YubaiDesignSystem
@testable import YubaiApp

/// Category icons: picks kept, names by meaning, unknown names on the tag, stable when the list is reordered.
@MainActor
final class CategoryIconTests: XCTestCase {
    private func icons(_ categories: [YubaiCore.Category]) -> [String: DS.Icon] {
        Dictionary(uniqueKeysWithValues: DS.Icon.categoryIcons(categories).filter { !$0.key.income }.map { ($0.key.name, $0.value) })
    }

    func testDefaultCategoriesAllHaveTheirOwnIcon() {
        let table = icons(YubaiCore.Category.defaults)
        let spending = YubaiCore.Category.defaults.filter { !$0.income && !$0.system }.map(\.name)
        let shown = spending.map { table[$0]! }
        XCTAssertEqual(Set(shown).count, shown.count, "no two default expense categories look alike")
        XCTAssertEqual(shown.filter { $0 == .catOther }.count, 1, "only 其他支出 shows the three dots")
        XCTAssertEqual(table["医疗健康"], .catHealth)
        XCTAssertEqual(table["人情家庭"], .catFamily)
    }

    func testTelecomAndDigitalDiffer() {
        let table = icons([YubaiCore.Category("数码"), YubaiCore.Category("通讯")])
        XCTAssertEqual(table["数码"], .catDigital)
        XCTAssertEqual(table["通讯"], .chat)
    }

    func testNamesShowTheirMeaningAndPicksStay() {
        var picked = YubaiCore.Category("下午茶"); picked.icon = DS.Icon.catFood.rawValue
        var pickedPet = YubaiCore.Category("猫粮"); pickedPet.icon = DS.Icon.catTag.rawValue
        let categories = [YubaiCore.Category("吃饭"), YubaiCore.Category("餐饮"), picked, pickedPet,
                          YubaiCore.Category("宠物"), YubaiCore.Category("母婴"), YubaiCore.Category("健身"),
                          YubaiCore.Category("加油"), YubaiCore.Category("服饰鞋包")]
        let table = icons(categories)
        XCTAssertEqual(table["下午茶"], .catFood, "a hand-picked icon stays even if another category shows it")
        XCTAssertEqual(table["猫粮"], .catTag, "a hand pick beats what the name means")
        XCTAssertEqual(table["吃饭"], .catFood)
        XCTAssertEqual(table["餐饮"], .catFood, "two names that mean the same share an icon")
        XCTAssertEqual(table["宠物"], .catPet)
        XCTAssertEqual(table["母婴"], .catKids)
        XCTAssertEqual(table["健身"], .catSport)
        XCTAssertEqual(table["加油"], .catCar)
        XCTAssertEqual(table["服饰鞋包"], .catClothes)
        XCTAssertEqual(icons(Array(categories.reversed())), table, "reordering moves nothing")
    }

    func testUnrecognizedNamesAlwaysShowTheTag() {
        let many = (0..<40).map { YubaiCore.Category("自定义\($0)") } + [YubaiCore.Category("啊啊啊"), YubaiCore.Category("园艺")]
        let table = icons(YubaiCore.Category.defaults + many)
        for category in many { XCTAssertEqual(table[category.name], .catTag, category.name) }
        XCTAssertEqual(table["其他支出"], .catOther, "the catch-all keeps its three dots")
        XCTAssertEqual(DS.Icon(category: "待整理", symbol: "", income: false), .catOther, "a name outside the ledger stays neutral")
    }

    func testNewCategoryStoresNoIcon() {
        var ledger = Ledger()
        ledger.categories = YubaiCore.Category.defaults
        for name in ["咖啡", "宠物", "园艺"] {
            XCTAssertNil(DS.Icon.newCategoryIcon(name: name, income: false, in: ledger), name)
        }
        XCTAssertNil(DS.Icon.newCategoryIcon(name: "红包", income: true, in: ledger))
    }

    func testEveryPickHasAVoiceOverName() {
        XCTAssertEqual(DS.Icon.expenseChoices.count, 48)
        XCTAssertEqual(Set(DS.Icon.expenseChoices).count, 48)
        XCTAssertEqual(DS.Icon.categoryChoices, DS.Icon.expenseChoices)
        XCTAssertEqual(DS.Icon.incomeChoices.count, 18)
        XCTAssertEqual(Set(DS.Icon.incomeChoices).count, 18)
        XCTAssertEqual(DS.Icon.categoryChoices(income: false), DS.Icon.expenseChoices)
        XCTAssertEqual(DS.Icon.categoryChoices(income: true), DS.Icon.incomeChoices)
        for icon in DS.Icon.expenseChoices + DS.Icon.incomeChoices {
            XCTAssertNotEqual(icon.choiceName, "图标", icon.rawValue)
        }
        XCTAssertEqual([DS.Icon.catPet, .catKids, .catSport, .catCar, .catClothes, .catTag].map(\.choiceName),
                       ["脚印", "大人和孩子", "跑步", "汽车", "上衣", "标签"])
    }

    func testHomeRowsUseTheLedgerCategoryIcon() {
        let categories = YubaiCore.Category.defaults
        CategoryIcons.configure(categories)
        defer { CategoryIcons.configure([]) }
        let account = Account(name: "卡", at: Dates.now)
        let entry = Entry(date: Dates.now, amount: 100, accountID: account.id, title: "挂号", category: "医疗健康")
        XCTAssertEqual(HomeDisplay.icon(entry, category: categories.first { $0.name == "医疗健康" }, name: "医疗健康"), .catHealth)
        var customIncome = YubaiCore.Category("年终奖", income: true)
        customIncome.icon = DS.Icon.incBonus.rawValue
        let bonus = Entry(date: Dates.now, amount: 500_000, nature: .income, accountID: account.id, title: "年终奖", category: "年终奖")
        XCTAssertEqual(HomeDisplay.icon(bonus, category: customIncome, name: "年终奖"), .incBonus)
        let salary = Entry(date: Dates.now, amount: 500_000, nature: .income, accountID: account.id, title: "工资", category: "工资奖金")
        XCTAssertEqual(HomeDisplay.icon(salary, category: categories.first { $0.name == "工资奖金" && $0.income }, name: "工资奖金"), .acctWallet)
    }

    /// YHU-17: a fixed flow with no pick and no brand / everyday match shows its category's icon everywhere.
    func testFixedFlowsWithoutABrandFallBackToTheirCategoryIcon() {
        var ledger = Ledger()
        CategoryIcons.configure(ledger.categories)
        defer { CategoryIcons.configure([]) }
        let salary = Plan(title: "工资", amount: 1_000_000, dueDate: Dates.now, frequency: .monthly, inflow: true, category: "工资奖金", nature: .income)
        ledger.plans = [salary]
        XCTAssertNil(DSBrandCatalog.resolve(name: "工资", slug: nil), "工资 matches no brand or everyday icon")
        XCTAssertEqual(DSBrandCatalog.categoryIcon(planID: salary.id, inflow: true, in: ledger), .acctWallet)
        XCTAssertEqual(DSBrandCatalog.categoryIcon("工资奖金", inflow: true, in: ledger), .acctWallet, "the editor and picker use the same lookup")
        XCTAssertEqual(DSBrandCatalog.categoryIcon(planID: nil, inflow: false, in: ledger), .catHousing, "a shared rent's bill")
        XCTAssertEqual(DSBrandCatalog.categoryIcon("已删掉的分类", inflow: false, in: ledger), .catOther)
        XCTAssertNotNil(DSBrandCatalog.resolve(name: "Netflix", slug: nil), "a brand name still wins over the category")
        XCTAssertEqual(DSBrandCatalog.resolve(name: "工资", slug: "netflix")?.slug, "netflix", "a picked icon wins over everything")
    }
}
