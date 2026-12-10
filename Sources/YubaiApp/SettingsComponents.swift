import SwiftUI
import YubaiCore
import YubaiDesignSystem

// MARK: Settings row

/// One 52 pt settings row: icon, name, then a value with a chevron or a switch.
struct DSSettingsRow: View {
    enum Accessory {
        case link(String)
        case toggle(Binding<Bool>)
    }
    let icon: DS.Icon?
    let name: String
    var tint: Color = DS.Color.ink2
    var valueTint: Color = DS.Color.ink3
    let accessory: Accessory
    var separator = true

    var body: some View {
        HStack(spacing: DS.Space.s12) {
            if let icon { DSIconView(icon: icon, size: DS.Size.icon, color: tint) }
            HStack(spacing: DS.Space.s8) {
                Text(name).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink).lineLimit(1)
                Spacer(minLength: DS.Space.s8)
                switch accessory {
                case .link(let value):
                    Text(value).dsText(DS.Font.tLabel).monospacedDigit().foregroundStyle(valueTint)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                    DSIconView(icon: .chevron, size: SettingsSpec.chevron, color: DS.Color.chevron)
                case .toggle(let isOn):
                    DSSwitch(title: name, isOn: isOn, showsTitle: false)
                }
            }
            .padding(.trailing, DS.Space.s12)
            .frame(minHeight: SettingsSpec.row)
            .overlay(alignment: .top) {
                if separator { DS.Color.separator.frame(height: DS.Stroke.hairline) }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The raised card that groups settings rows.
struct DSSettingsCard<Content: View>: View {
    var leading = SettingsSpec.cardInset
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: .zero, content: content)
            .padding(.leading, leading)
            .background(DS.Color.raised)
            .clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous))
    }
}

// MARK: Brand tile

/// A brand's glyph on its own colour, else the category's icon on a neutral tile (YHU-17: never a monogram).
struct DSBrandTile: View {
    enum Shape { case square, circle }
    let name: String
    var slug: String? = nil
    var size: CGFloat = SettingsSpec.rowTile
    var shape: Shape = .square
    var ring: Color? = nil
    /// Shown when neither the pick nor the name finds a brand or everyday icon: the flow's category icon.
    var fallback: DS.Icon = .catOther
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let brand = DSBrandCatalog.resolve(name: name, slug: slug)
        ZStack {
            if let brand {
                tileShape.fill(brand.color)
                Image("Brand-" + brand.slug).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(brand.light ? DS.Color.ink : DS.Color.onBrand)
                    .frame(width: size * SettingsSpec.glyphShare, height: size * SettingsSpec.glyphShare)
            } else {
                // track sits darker than raised rows, surface and warnSoft calendar cells in both schemes.
                tileShape.fill(DS.Color.track)
                DSIconView(icon: fallback, size: size * SettingsSpec.glyphShare, color: DS.Color.ink2)
            }
        }
        .frame(width: size, height: size)
        .overlay {
            if brand?.dark == true && scheme == .dark { tileShape.strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.hairline) }
        }
        .overlay {
            if let ring { tileShape.inset(by: -DS.Stroke.focus / 2).stroke(ring, lineWidth: DS.Stroke.focus) }
        }
        .accessibilityHidden(true)
    }

    private var tileShape: AnyInsettableShape {
        switch shape {
        case .square: AnyInsettableShape(RoundedRectangle(cornerRadius: size * SettingsSpec.tileRadius, style: .continuous))
        case .circle: AnyInsettableShape(Circle())
        }
    }
}

/// Type-erased insettable shape so square and circle tiles share one view.
struct AnyInsettableShape: InsettableShape {
    private let base: any InsettableShape
    init(_ base: some InsettableShape) { self.base = base }
    func path(in rect: CGRect) -> Path { base.path(in: rect) }
    func inset(by amount: CGFloat) -> AnyInsettableShape { AnyInsettableShape(base.inset(by: amount)) }
}

/// Brand lookups are cached: `BrandIcons.match` scans the whole catalog.
@MainActor enum DSBrandCatalog {
    struct Brand {
        let slug: String
        let color: Color
        let dark: Bool
        let light: Bool
    }
    private static var byName: [String: String?] = [:]
    private static var bySlug: [String: Brand] = [:]

    static func resolve(name: String, slug: String?) -> Brand? {
        let found: String?
        if let slug { found = slug }
        else if let cached = byName[name] { found = cached }
        else { found = BrandIcons.tile(for: name)?.slug; byName[name] = found }
        return found.flatMap(brand)
    }

    static func brand(_ slug: String) -> Brand? {
        if let cached = bySlug[slug] { return cached }
        guard let icon = BrandIcons.icon(slug), let rgb = rgb(icon.hex) else { return nil }
        let luminance = 0.2126 * rgb.r + 0.7152 * rgb.g + 0.0722 * rgb.b
        let brand = Brand(slug: slug, color: Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b),
                          dark: luminance < SettingsSpec.darkBrandLuminance, light: luminance > SettingsSpec.lightBrandLuminance)
        bySlug[slug] = brand
        return brand
    }

    /// 常用: everyday Chinese fixed costs first (canvas YHU-14 S1).
    static let featured = ["wechat-pay", "alipay", "taobao", "jd", "meituan", "pinduoduo", "tencent-video", "iqiyi", "bilibili",
                           "netease-cloud-music", "qq-music", "china-mobile", "china-unicom", "china-telecom", "state-grid",
                           "cmbchina", "icbc", "apple", "icloud"]

    /// One group of the icon picker's browse list: 常用, 生活, then the catalog's categories (canvas YHU-14 S1).
    struct Section: Identifiable {
        let id: String
        let title: String
        let slugs: [String]
    }

    /// Browse order and short names of the catalog's categories (canvas YHU-14 chips).
    private static let groups: [(id: String, title: String)] = [
        ("finance", "金融"), ("utilities_mobility", "出行缴费"), ("media", "影音"), ("ecommerce", "购物"),
        ("gaming_social", "社交游戏"), ("lifestyle", "餐饮消费"), ("productivity", "办公"), ("ai", "AI"), ("cloud_dev", "开发"),
    ]

    /// Every icon once: 常用, 生活, then each category without the ones already in 常用.
    static let sections: [Section] = {
        let common = featured.filter { brand($0) != nil }
        let pinned = Set(common)
        return [Section(id: "featured", title: "常用", slugs: common),
                Section(id: "life", title: "生活", slugs: BrandIcons.life.map(\.slug))]
            + groups.map { group in
                Section(id: group.id, title: group.title,
                        slugs: BrandIcons.catalog.filter { $0.category == group.id && !pinned.contains($0.slug) }.map(\.slug))
            }
    }()

    /// Search results, everyday icons first; an empty query finds nothing (the picker browses `sections`).
    static func search(_ query: String) -> [String] {
        BrandIcons.search(query.trimmingCharacters(in: .whitespacesAndNewlines), life: true).map(\.slug)
    }

    /// A fixed flow's category icon (YHU-17), the same lookup the editor's name tile and the icon picker's 自动 use.
    static func categoryIcon(_ category: String, inflow: Bool, in ledger: Ledger) -> DS.Icon {
        ledger.categories.first { $0.name == category && $0.income == inflow }?.entryIcon ?? .catOther
    }

    /// The fallback icon for a fixed-flow row: its plan's category, a shared rent's 居住 / 其他收入.
    static func categoryIcon(planID: UUID?, inflow: Bool, in ledger: Ledger) -> DS.Icon {
        categoryIcon(FixedFlows.iconCategory(planID: planID, inflow: inflow, in: ledger), inflow: inflow, in: ledger)
    }

    private static func rgb(_ hex: String?) -> (r: Double, g: Double, b: Double)? {
        guard let hex, hex.count == 7, hex.first == "#", let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return (Double((value >> 16) & 255) / 255, Double((value >> 8) & 255) / 255, Double(value & 255) / 255)
    }
}

// MARK: Share chips

/// The four 「云端能看到」 chips.
struct DSShareChips: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        var on: Bool
    }
    let items: [Item]
    var enabled = true
    var toggle: (String) -> Void = { _ in }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.s8), count: SettingsSpec.shareColumns),
                  spacing: DS.Space.s8) {
            ForEach(items) { item in
                Button { toggle(item.id) } label: {
                    HStack(spacing: DS.Space.s4) {
                        DSIconView(icon: item.on ? .done : .close, size: SettingsSpec.shareMark,
                                   color: item.on ? DS.Color.accentInk : DS.Color.ink3)
                        Text(item.title).dsText(DS.Font.tSub).lineLimit(1)
                            .foregroundStyle(item.on ? DS.Color.accentInk : DS.Color.ink3)
                    }
                    .frame(maxWidth: .infinity, minHeight: SettingsSpec.shareChip)
                    .background(item.on ? DS.Color.accentSoft : .clear, in: DS.Shape.pill)
                    .overlay {
                        if !item.on { DS.Shape.pill.strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.hairline) }
                    }
                    .contentShape(DS.Shape.pill)
                }
                .dsPressStyle()
                .disabled(!enabled)
                .accessibilityLabel(item.title)
                .accessibilityValue(item.on ? "能看到" : "看不到")
                .accessibilityAddTraits(item.on ? .isSelected : [])
                .accessibilityIdentifier("cloudShare_" + item.id)
            }
        }
        .opacity(enabled ? 1 : SettingsSpec.disabledOpacity)
    }
}

// MARK: Account type grid

/// 储蓄卡 / 信用卡 / 支付宝 / 微信 / 现金 / 投资.
struct DSTypeGrid: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        let icon: DS.Icon
    }
    let items: [Item]
    let selection: String
    var select: (String) -> Void = { _ in }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.s8), count: SettingsSpec.typeColumns),
                  spacing: DS.Space.s8) {
            ForEach(items) { item in
                let selected = item.id == selection
                Button { select(item.id) } label: {
                    VStack(spacing: DS.Space.s4) {
                        DSIconView(icon: item.icon, size: SettingsSpec.typeIcon, color: selected ? DS.Color.accentInk : DS.Color.ink2)
                        Text(item.title).dsText(selected ? DS.Font.tSubStrong : DS.Font.tSub)
                            .foregroundStyle(selected ? DS.Color.accentInk : DS.Color.ink2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: SettingsSpec.typeTile)
                    .background(selected ? DS.Color.raised : DS.Color.surface,
                                in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                            .strokeBorder(selected ? DS.Color.accent : .clear, lineWidth: DS.Stroke.focus)
                    }
                    .contentShape(.rect(cornerRadius: DS.Radius.s, style: .continuous))
                }
                .dsPressStyle()
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("accountType_" + item.id)
            }
        }
    }
}

// MARK: Day grid

/// 1–28 plus 每月最后一天 spanning three columns.
struct DSDayGrid: View {
    let selection: Int?
    var cellHeight = SettingsSpec.dayCell
    var identifier = "cycleDay_"
    var select: (Int) -> Void = { _ in }

    var body: some View {
        Grid(horizontalSpacing: SettingsSpec.dayGap, verticalSpacing: SettingsSpec.dayGap) {
            ForEach(0..<DSLayout.dayGridRows, id: \.self) { row in
                GridRow {
                    ForEach(1...DSLayout.weekdays, id: \.self) { column in
                        cell(row * DSLayout.weekdays + column)
                    }
                }
            }
            GridRow {
                lastDay.gridCellColumns(SettingsSpec.lastDaySpan)
            }
        }
    }

    private func cell(_ day: Int) -> some View {
        let selected = selection == day
        return Button { select(day) } label: {
            Text("\(day)").dsText(selected ? DS.Font.tTitle : DS.Font.tBody).monospacedDigit()
                .foregroundStyle(selected ? DS.Color.onAccent : DS.Color.ink)
                .frame(maxWidth: .infinity, minHeight: cellHeight)
                .background(selected ? DS.Color.accent : DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                .contentShape(.rect(cornerRadius: DS.Radius.s, style: .continuous))
        }
        .dsPressStyle()
        .accessibilityLabel("\(day) 日")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier + "\(day)")
    }

    private var lastDay: some View {
        let selected = selection == CycleStart.lastDay
        return Button { select(CycleStart.lastDay) } label: {
            Text("每月最后一天").dsText(selected ? DS.Font.tLabelStrong : DS.Font.tPill)
                .foregroundStyle(selected ? DS.Color.onAccent : DS.Color.ink)
                .frame(maxWidth: .infinity, minHeight: cellHeight)
                .background(selected ? DS.Color.accent : DS.Color.surface, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                .contentShape(.rect(cornerRadius: DS.Radius.s, style: .continuous))
        }
        .dsPressStyle()
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier + "last")
    }
}

// MARK: Split bar

/// 先攒 share against what is left to spend.
struct DSSplitBar: View {
    let share: Double
    var body: some View {
        GeometryReader { geometry in
            let width = max(0, geometry.size.width - OverviewSpec.barGap)
            let filled = width * min(1, max(0, share))
            HStack(spacing: OverviewSpec.barGap) {
                UnevenRoundedRectangle(topLeadingRadius: SettingsSpec.barRadius, bottomLeadingRadius: SettingsSpec.barRadius, style: .continuous)
                    .fill(DS.Color.accent).frame(width: filled)
                UnevenRoundedRectangle(bottomTrailingRadius: SettingsSpec.barRadius, topTrailingRadius: SettingsSpec.barRadius, style: .continuous)
                    .fill(DS.Color.track)
            }
        }
        .frame(height: SettingsSpec.previewBar)
        .accessibilityHidden(true)
    }
}

// MARK: Gallery

/// Gallery specimens for the settings components.
struct SettingsGallerySpecimen: View {
    let component: String
    @State private var on = true
    @State private var off = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s16) {
            switch component {
            case "BrandTile":
                HStack(spacing: DS.Space.s12) {
                    ForEach([DS.Size.brandTile, SettingsSpec.rowTile, RedrawSpec.planIconTile], id: \.self) { size in
                        DSBrandTile(name: "Netflix", slug: "netflix", size: size)
                    }
                }
                HStack(spacing: DS.Space.s12) {
                    DSBrandTile(name: "健身", size: SettingsSpec.rowTile, fallback: .catSport)
                    DSBrandTile(name: "工资", size: SettingsSpec.rowTile, shape: .circle, fallback: .acctWallet)
                    DSBrandTile(name: "Spotify", slug: "spotify", size: SettingsSpec.rowTile)
                    DSBrandTile(name: "Apple", slug: "apple", size: SettingsSpec.rowTile)
                    DSBrandTile(name: "Notion", slug: "notion", size: SettingsSpec.rowTile)
                }
            case "SettingsRow":
                DSSettingsCard {
                    DSSettingsRow(icon: .cycle, name: "周期起始日", tint: DS.Color.accentInk, accessory: .link("每月 10 日"), separator: false)
                    DSSettingsRow(icon: .bolt, name: "快速记账", accessory: .link("Apple Pay"))
                    DSSettingsRow(icon: .lock, name: "面容 ID 解锁", accessory: .toggle($on))
                    DSSettingsRow(icon: .cloud, name: "iCloud 同步", accessory: .toggle($off))
                }
            case "ShareChips":
                DSShareChips(items: [.init(id: "amount", title: "金额", on: true), .init(id: "category", title: "分类", on: true),
                                     .init(id: "note", title: "备注", on: false), .init(id: "account", title: "账户", on: false)])
                DSShareChips(items: [.init(id: "amount", title: "金额", on: true), .init(id: "category", title: "分类", on: true),
                                     .init(id: "note", title: "备注", on: false), .init(id: "account", title: "账户", on: false)], enabled: false)
            case "TypeGrid":
                DSTypeGrid(items: AccountType.gridItems, selection: AccountType.debit.rawValue)
            default:
                DSDayGrid(selection: 10)
                DSDayGrid(selection: CycleStart.lastDay, identifier: "galleryLastDay_")
            }
        }
        .padding(DS.Space.s20)
        .background(DS.Color.bg)
    }
}
