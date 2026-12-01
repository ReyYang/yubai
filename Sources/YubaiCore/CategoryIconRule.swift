import Foundation

/// Which icon a ledger category shows, as a design-system icon name (`icon.glyphs` in design-tokens.json).
/// The design system knows its own tables (exact names, stored SF symbols) and passes what they say;
/// this decides the order and the fallback, so the rule is testable without SwiftUI.
public enum CategoryIconRule {
    /// What a category's name means when no exact name matches. Raw values are the glyph names.
    public enum Meaning: String, CaseIterable, Sendable {
        case pet = "cat-pet", kids = "cat-kids", sport = "cat-sport", car = "cat-car", clothes = "cat-clothes"
        /// A name whose meaning is not recognized.
        case tag = "cat-tag"

        /// Words a name may contain, in order; the first meaning with a match wins.
        static let words: [(Meaning, [String])] = [
            (.pet, ["宠物", "猫", "狗"]),
            (.kids, ["孩子", "育儿", "母婴"]),
            (.sport, ["运动", "健身"]),
            (.car, ["车", "加油", "停车"]),
            (.clothes, ["衣", "服饰", "鞋"]),
        ]

        /// What the name means; `.tag` when none of the words appear.
        public init(name: String) {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            self = Self.words.first { _, words in words.contains { name.contains($0) } }?.0 ?? .tag
        }
    }

    /// The icon name a category shows, in this order: the hand pick in 编辑分类 (never changed by a rule);
    /// an exact known name; what the name means; its stored symbol; else the tag.
    /// Income, system and catch-all categories never get a meaning or the tag: nil leaves the caller's own fallback.
    /// - Parameters:
    ///   - isGlyph: whether the design system has a glyph by that name; a stale pick is skipped.
    ///   - named: the glyph for an exact known name.
    ///   - symbol: the glyph for the stored symbol, nil when the symbol says nothing (the generic default).
    public static func icon(for category: Category, isGlyph: (String) -> Bool, named: String?, symbol: String?) -> String? {
        if let picked = category.icon, isGlyph(picked) { return picked }
        if let named { return named }
        if category.income || category.system || category.isCatchAll { return symbol }
        let meaning = Meaning(name: category.name)
        if meaning != .tag { return meaning.rawValue }
        return symbol ?? Meaning.tag.rawValue
    }
}
