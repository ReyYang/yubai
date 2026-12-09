import Foundation
import YubaiCore

extension DS.Icon {
    /// Ledgers store SF Symbol names for categories; every screen draws them through this table.
    /// A category's icon: the one picked in 编辑分类, then a known name, then what the name means
    /// (expense only), then its stored symbol. Unknown names, including ones from older ledgers, fall back to `.catOther`;
    /// ledger categories use `init(ledgerCategory:)`, which shows the tag instead.
    public init(category name: String, symbol: String, income: Bool, icon: String? = nil) {
        var category = YubaiCore.Category(name, symbol, income: income)
        category.icon = icon
        let ruled = Self.ruled(category)
        let known = ruled == DS.Icon.catTag.rawValue && icon != ruled ? nil : ruled
        self = known.flatMap(DS.Icon.init(rawValue:)) ?? DS.Icon(symbol: symbol, income: income)
    }
    /// A ledger category's icon (CategoryIconRule): an expense category whose name means nothing known shows the tag.
    public init(ledgerCategory category: YubaiCore.Category) {
        self = Self.ruled(category).flatMap(DS.Icon.init(rawValue:)) ?? DS.Icon(symbol: category.symbol, income: category.income)
    }
    private static func ruled(_ category: YubaiCore.Category) -> String? {
        let symbol = category.symbol == "gift" ? DS.Icon(symbol: "gift", income: category.income) : storedSymbols[category.symbol]
        return CategoryIconRule.icon(for: category, isGlyph: { DS.Icon(rawValue: $0) != nil },
                                     named: categoryNames[category.name]?.rawValue, symbol: symbol?.rawValue)
    }
    /// 新建/编辑分类 · 图标（YHU-11 #9 / 6A）：支出 48 个（8×6）+ 收入 18 个（3×6）。
    public static let expenseChoices: [DS.Icon] = [
        .catFood, .catRestaurant, .catTakeaway, .catCoffee, .catDessert, .catDrink,
        .catSnack, .catGrocery, .catTransport, .catTaxi, .catCar, .catFuel,
        .catBike, .catTrain, .catFlight, .catHotel, .catTravel, .catHousing,
        .catUtility, .catWifi, .catFurniture, .catRepair, .catShopping, .catClothes,
        .catDaily, .catExpress, .catBeauty, .catDigital, .catLaptop, .catCamera,
        .catFun, .catMovie, .catMusic, .catGame, .catMembership, .catSport,
        .catHealth, .catMedical, .catLearning, .catEdu, .catKids, .catPet,
        .catPlant, .catFamily, .catInsurance, .catFees, .catTag, .catOther,
    ]
    public static let incomeChoices: [DS.Icon] = [
        .incSalary, .incBonus, .incSideJob, .incTrophy, .incGift, .incInvestment,
        .incDividend, .incInterest, .incRent, .incResale, .incSubsidy, .reimburse,
        .refund, .bolt, .acctCash, .acctDebit, .heart, .catOther,
    ]
    public static func categoryChoices(income: Bool) -> [DS.Icon] {
        income ? incomeChoices : expenseChoices
    }
    /// Default expense icon choices (48 icons).
    public static let categoryChoices: [DS.Icon] = expenseChoices
    /// What VoiceOver says for each pick in 新建/编辑分类 · 图标.
    public var choiceName: String {
        switch self {
        case .catLearning: "书本"; case .catFood: "碗"; case .catCoffee: "咖啡杯"; case .catTransport: "地铁"
        case .catShopping: "购物袋"; case .catHousing: "房子"; case .catHealth: "药箱"; case .catBeauty: "剪刀"
        case .catFun: "娱乐"; case .catTravel: "行李箱"; case .catFamily: "礼物"; case .catInsurance: "盾牌"
        case .catFees: "票据"; case .catDigital: "手机"; case .catDaily: "商店"; case .catGrocery: "菜篮"
        case .catOther: "三个点"; case .catMembership: "会员皇冠"
        case .catPet: "脚印"; case .catKids: "大人和孩子"; case .catSport: "跑步"; case .catCar: "汽车"
        case .catClothes: "上衣"; case .catTag: "标签"
        case .catRestaurant: "餐具"; case .catTakeaway: "外卖"; case .catDessert: "甜点"; case .catDrink: "酒水"
        case .catSnack: "零食"; case .catTaxi: "打车"; case .catFlight: "机票"; case .catTrain: "火车"
        case .catFuel: "加油"; case .catBike: "骑行"; case .catUtility: "水电"; case .catWifi: "宽带"
        case .catRepair: "维修"; case .catFurniture: "家居"; case .catMovie: "电影"; case .catMusic: "音乐"
        case .catGame: "游戏手柄"; case .catCamera: "摄影"; case .catLaptop: "电脑"; case .catEdu: "课程"
        case .catPlant: "绿植"; case .catHotel: "酒店"; case .catExpress: "快递"; case .catMedical: "看病"
        case .incSalary: "公文包"; case .incBonus: "奖金红包"; case .incSideJob: "兼职工具"; case .incTrophy: "奖杯"
        case .incGift: "礼盒"; case .incInvestment: "走势"; case .incDividend: "钱币"; case .incInterest: "利息"
        case .incRent: "租金"; case .incResale: "转卖"; case .incSubsidy: "补贴"; case .reimburse: "报销单"
        case .refund: "退款"; case .bolt: "创作"; case .acctCash: "现金"; case .acctDebit: "银行卡"
        case .heart: "心意"
        default: "图标"
        }
    }
    public struct CategoryKey: Hashable {
        public let name: String
        public let income: Bool
        public init(name: String, income: Bool) { self.name = name; self.income = income }
    }
    /// Every category's icon in one ledger. Picks made in 编辑分类 stay as chosen; every other category shows
    /// what its name or symbol means, and a name with no known meaning shows the tag. Two categories may look
    /// alike when their names mean the same thing; an icon never moves when the list is reordered or grows.
    public static func categoryIcons(_ categories: [YubaiCore.Category]) -> [CategoryKey: DS.Icon] {
        var result: [CategoryKey: DS.Icon] = [:]
        for category in categories {
            result[CategoryKey(name: category.name, income: category.income)] = DS.Icon(ledgerCategory: category)
        }
        return result
    }
    public init(symbol: String, income: Bool = false) {
        if symbol == "gift" { self = income ? .incGift : .catFamily; return }
        self = Self.storedSymbols[symbol] ?? .catOther
    }
    private static let categoryNames: [String: DS.Icon] = [
        "吃饭": .catFood, "餐饮": .catFood, "咖啡": .catCoffee, "咖啡茶饮": .catCoffee,
        "交通": .catTransport, "出行": .catTransport, "买菜": .catGrocery, "生鲜买菜": .catGrocery,
        "购物": .catShopping, "居住": .catHousing, "住房": .catHousing, "娱乐": .catFun,
        "日用": .catDaily, "日用百货": .catDaily, "数码": .catDigital, "数码电器": .catDigital,
        // 通讯 is talking to people, not a device: its own bubble, so it never looks like 数码.
        "通讯": .chat,
        "工资": .incSalary, "奖金": .incSalary, "工资奖金": .incSalary, "兼职劳务": .incSideJob,
        "礼金赠与": .incGift, "投资收益": .incInvestment, "二手转卖": .incResale,
        "报销": .reimburse, "退款": .refund,
    ]
    private static let storedSymbols: [String: DS.Icon] = [
        // Default expense categories.
        "fork.knife": .catFood, "bag": .catShopping, "tram": .catTransport, "house": .catHousing,
        "cross.case": .catHealth, "scissors": .catBeauty, "sparkles": .catFun, "suitcase": .catTravel,
        "repeat": .catMembership, "book": .catLearning, "checkmark.shield": .catInsurance,
        "percent": .catFees, "ellipsis": .catOther,
        // Default income categories.
        "briefcase": .incSalary, "hammer": .incSideJob, "chart.line.uptrend.xyaxis": .incInvestment,
        "receipt": .reimburse, "arrow.triangle.2.circlepath": .incResale, "arrow.2.circlepath": .incResale,
        "arrow.left.arrow.right": .transfer,
        // Older ledgers and imports.
        "takeoutbag.and.cup.and.straw": .catFood, "cup.and.saucer": .catCoffee,
        "car": .catTransport, "bus": .catTransport, "basket": .catGrocery, "cart": .catGrocery,
        "shoppingbag": .catShopping, "house.fill": .catHousing, "ticket": .catFun, "gamecontroller": .catFun,
        "shippingbox": .catDaily, "iphone": .catDigital, "desktopcomputer": .catDigital,
        // "square.grid.2x2" is the default symbol of a category added by name: it says nothing, so it is not here.
        "banknote": .incSalary,
        // Nature fallbacks written by ManualBookkeeping.
        "arrow.down.left": .dirIncome, "arrow.up.right": .dirExpense, "arrow.uturn.backward": .refund,
        "person.2": .split, "circle.dotted": .radioOff,
    ]
}
