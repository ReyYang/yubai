import Foundation

public struct BrandIcon: Decodable, Equatable, Sendable {
    public var slug: String
    public var name: String
    /// The name people say in Chinese (「山姆会员商店」, 「Apple 播客」).
    public var nameZh: String
    /// A `BrandIcons.categories` id.
    public var category: String
    /// `cn` or `global`.
    public var region: String
    public var keywords: [String]
    public var license: String
    /// The glyph's own fill colour, `#RRGGBB`.
    public var hex: String?

    enum CodingKeys: String, CodingKey {
        case slug, name, nameZh = "name_zh", category, region, keywords, license, hex
    }
}

/// One of the catalog's groups (「银行、支付与金融」).
public struct BrandCategory: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var nameZh: String

    enum CodingKeys: String, CodingKey { case id, nameZh = "name_zh" }
}

/// The bundled catalog is the only name/keyword mapping, also used for credits.
public enum BrandIcons {
    private struct Catalog: Decodable {
        var categories: [BrandCategory]
        var icons: [BrandIcon]
    }
    private static let bundled: Catalog = {
        guard let url = Bundle.module.url(forResource: "brand-icons", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Catalog.self, from: data) else {
            return Catalog(categories: [], icons: [])
        }
        return value
    }()
    public static var catalog: [BrandIcon] { bundled.icons }
    public static var categories: [BrandCategory] { bundled.categories }
    public static var licenses: [String] { Array(Set(catalog.map(\.license))).sorted() }

    public static func match(_ name: String) -> BrandIcon? {
        let name = normalize(name)
        guard !name.isEmpty else { return nil }
        // Prefer the most specific keyword, then an exact catalog name, then
        // catalog order. Latin fragments require word boundaries (API ≠ capital).
        var best: (icon: BrandIcon, length: Int, exact: Bool)?
        for icon in catalog {
            for word in icon.keywords + [icon.nameZh] {
                let key = normalize(word)
                guard !key.isEmpty, contains(name, keyword: key) else { continue }
                let exact = name == normalize(icon.name)
                if best == nil || key.count > best!.length || (key.count == best!.length && exact && !best!.exact) {
                    best = (icon, key.count, exact)
                }
            }
        }
        return best?.icon
    }
    /// Every icon whose name, Chinese name, keyword or category reads as `query`, best first: a name that starts
    /// with it, then a name or keyword holding it, then the rest of its category. Spaces are ignored, so
    /// 「铁路12306」 finds 「铁路 12306」. An empty query finds nothing.
    public static func search(_ query: String) -> [BrandIcon] {
        let key = squeeze(query)
        guard !key.isEmpty else { return [] }
        let groups = Set(categories.filter { squeeze($0.nameZh).contains(key) }.map(\.id))
        var ranked: [(icon: BrandIcon, rank: Int)] = []
        for icon in catalog {
            let names = [icon.name, icon.nameZh].map(squeeze)
            let rank: Int
            if names.contains(where: { $0.hasPrefix(key) }) { rank = 0 }
            else if (names + icon.keywords.map(squeeze)).contains(where: { $0.contains(key) }) { rank = 1 }
            else if groups.contains(icon.category) { rank = 2 }
            else { continue }
            ranked.append((icon, rank))
        }
        // A stable sort keeps catalog order inside each rank.
        return ranked.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element.icon)
    }

    private static func squeeze(_ text: String) -> String {
        normalize(text).filter { !$0.isWhitespace }
    }
    private static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    private static func contains(_ name: String, keyword: String) -> Bool {
        guard name.contains(keyword) else { return false }
        let latin = keyword.unicodeScalars.allSatisfy { $0.value < 128 }
        guard latin else { return name.contains(keyword) }
        let pattern = "(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for: keyword) + "(?![a-z0-9])"
        return name.range(of: pattern, options: .regularExpression) != nil
    }
}
