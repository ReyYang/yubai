import XCTest
@testable import YubaiCore

/// What a category's name means for its icon; an unrecognized name always shows the tag.
final class CategoryIconRuleTests: XCTestCase {
    private func icon(_ category: YubaiCore.Category, named: String? = nil, symbol: String? = nil) -> String? {
        CategoryIconRule.icon(for: category, isGlyph: { $0.hasPrefix("cat-") || $0.hasPrefix("inc-") }, named: named, symbol: symbol)
    }

    func testNamesByMeaning() {
        let expected: [String: CategoryIconRule.Meaning] = [
            "宠物": .pet, "猫粮": .pet, "遛狗": .pet,
            "孩子": .kids, "育儿": .kids, "母婴用品": .kids,
            "运动": .sport, "健身房": .sport,
            "加油": .car, "停车费": .car, "养车": .car,
            "衣服": .clothes, "服饰": .clothes, "买鞋": .clothes,
        ]
        for (name, meaning) in expected {
            XCTAssertEqual(CategoryIconRule.Meaning(name: name), meaning, name)
            XCTAssertEqual(icon(YubaiCore.Category(name)), meaning.rawValue, name)
        }
    }

    func testAnUnrecognizedNameAlwaysShowsTheTag() {
        XCTAssertEqual(CategoryIconRule.Meaning(name: "啊啊啊"), .tag)
        for name in ["啊啊啊", "园艺", "自定义1", "自定义2"] {
            XCTAssertEqual(icon(YubaiCore.Category(name)), "cat-tag", name)
        }
    }

    func testAHandPickNeverChanges() {
        var picked = YubaiCore.Category("宠物")
        picked.icon = "cat-food"
        XCTAssertEqual(icon(picked, named: "cat-coffee", symbol: "cat-other"), "cat-food")
        picked.icon = "cat-tag"
        XCTAssertEqual(icon(picked), "cat-tag")
        picked.icon = "no-such-glyph"
        XCTAssertEqual(icon(picked), "cat-pet", "a stale pick falls back to the name")
    }

    func testExactNamesComeFirstThenMeaningThenSymbol() {
        XCTAssertEqual(icon(YubaiCore.Category("咖啡"), named: "cat-coffee"), "cat-coffee")
        XCTAssertEqual(icon(YubaiCore.Category("车费"), symbol: "cat-transport"), "cat-car", "the name's meaning beats a stored symbol")
        XCTAssertEqual(icon(YubaiCore.Category("餐饮", "fork.knife"), symbol: "cat-food"), "cat-food")
    }

    func testIncomeSystemAndCatchAllNeverTakeTheTagOrAMeaning() {
        XCTAssertNil(icon(YubaiCore.Category("宠物寄养", income: true)))
        XCTAssertEqual(icon(YubaiCore.Category("红包", "gift", income: true), symbol: "inc-gift"), "inc-gift")
        XCTAssertNil(icon(YubaiCore.Category("内部移动", system: true)))
        XCTAssertEqual(icon(YubaiCore.Category("其他支出", "ellipsis"), symbol: "cat-other"), "cat-other")
    }
}
