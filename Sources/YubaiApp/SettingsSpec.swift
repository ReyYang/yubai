import OSLog
import YubaiDesignSystem
import SwiftUI

/// Settings, account and first-open numbers with no design token.
extension SettingsSpec {
    // Shared
    /// The small accent-soft action pill: 快速记账 · 打开 / 添加.
    static let pillLabel = DS.TextStyle(size: 14, lineHeight: 20, weight: .semibold, tracking: 0, family: .text, relativeTo: .subheadline, monospacedDigit: false)
    static let pillInset: CGFloat = 14
    static let pillHeight: CGFloat = 32
    // design-v2 canvas Main.dc.html 快速记账 / 卡对应的账户 / 商户记到哪个分类
    static let quickCount = DS.TextStyle(size: 26, lineHeight: 30, weight: .semibold, tracking: 0, family: .text, relativeTo: .title2, monospacedDigit: true)
    static let quickRow: CGFloat = 60
    static let pickerMaxHeight: CGFloat = 420
    static let row: CGFloat = 52 // canvas Settings.dc.html: settings rows, SettingsMore.dc.html: account edit rows
    static let groupGap: CGFloat = 22 // canvas Settings.dc.html: gap between cards and above the version
    static let cardInset: CGFloat = 14 // canvas Settings.dc.html: card leading inset, weekend row, key field
    static let chevron: CGFloat = 14 // canvas Settings.dc.html: row chevron
    static let previewBar: CGFloat = 10 // canvas Settings.dc.html: cycle preview, SettingsMore.dc.html: split bar, Onboard.dc.html: progress
    static let barRadius: CGFloat = 5 // canvas SettingsMore.dc.html: split bar outer radius
    static let labelsTop: CGFloat = 6 // canvas SettingsMore.dc.html: split labels, Onboard.dc.html: progress labels
    static let headerTop: CGFloat = 6 // canvas Settings.dc.html: recurring header and category segmented control
    static let cardTop: CGFloat = 14 // canvas Settings.dc.html: calendar and list cards

    // 周期起始日
    static let dayGap: CGFloat = 6 // canvas Settings.dc.html: day grid gap
    static let dayCell: CGFloat = 40 // canvas Settings.dc.html: day cell
    static let onboardDayCell: CGFloat = 42 // canvas Onboard.dc.html: step 1 day cell
    static let lastDaySpan = 3 // canvas Settings.dc.html: 每月最后一天 spans three columns
    static let previewTop: CGFloat = 18 // canvas Settings.dc.html: preview bar top
    static let previewGap: CGFloat = 3 // canvas Settings.dc.html: gap between the two halves
    static let markerWidth: CGFloat = 2 // canvas Settings.dc.html: today marker
    static let markerHeight: CGFloat = 18 // canvas Settings.dc.html: today marker
    static let labelGap: CGFloat = 8 // canvas Settings.dc.html: preview labels top

    // 固定收支
    static let monthHeader: CGFloat = 36 // canvas Settings.dc.html: calendar month header and arrow buttons
    static let calendarInset: CGFloat = 10 // canvas Settings.dc.html: calendar card padding
    static let weekdayRow: CGFloat = 20 // canvas Settings.dc.html: weekday row
    static let calendarCell: CGFloat = 52 // OpenDesign yhu-11-ux-fixes.html v4 (#5 / 2C): taller day cells for balanced marks
    static let calendarRowGap: CGFloat = 4 // OpenDesign yhu-11-ux-fixes.html v4: day grid row spacing
    static let calendarArrow: CGFloat = 16 // canvas Settings.dc.html: month arrows
    static let calendarMarkSingle: CGFloat = 22 // OpenDesign yhu-11-ux-fixes.html v4 (#5): single mark tile size
    static let calendarPendingDot: CGFloat = 5 // OpenDesign yhu-11-ux-fixes.html v4 (#6): amber pending indicator dot
    static let markTop: CGFloat = 5 // OpenDesign yhu-11-ux-fixes.html v4: date top inset
    static let markGap: CGFloat = 4 // OpenDesign yhu-11-ux-fixes.html v4: date to marks gap
    static let markOverlap: CGFloat = 5 // OpenDesign yhu-11-ux-fixes.html v4: second mark offset
    static let subRow: CGFloat = 60 // OpenDesign yhu-11-ux-fixes.html v4 (#5): subscription rows
    static let rowTile: CGFloat = 36 // OpenDesign yhu-11-ux-fixes.html v4 (#5): aligns with DS.Size.iconTile
    static let tileRadius: CGFloat = 0.25 // canvas SettingsMore.dc.html: brand tile radius / size
    static let glyphShare: CGFloat = 0.56 // canvas SettingsMore.dc.html: glyph / tile
    static let monogramShare: CGFloat = 0.44 // canvas Settings.dc.html: monogram on tile
    static let monogramMinimum: CGFloat = 10 // canvas Settings.dc.html: monogram on an 18 pt mark
    static let darkBrandLuminance = 0.08 // canvas SettingsMore.dc.html: near-black brands get a separator ring
    static let lightBrandLuminance = 0.7 // SPEC §3.1: light brands use an ink glyph

    // 分类
    static let segmentWidth: CGFloat = 200 // canvas Settings.dc.html: 支出 / 收入
    static let categoryChevron: CGFloat = 16 // canvas Settings.dc.html: category chevron
    static let chevronColumn: CGFloat = 20 // canvas Settings.dc.html: chevron column
    static let addIcon: CGFloat = 13 // canvas Settings.dc.html: 添加小类 plus
    static let openGap: CGFloat = 8 // canvas Settings.dc.html: below the open card

    // 余白的 AI
    static let aiCard: CGFloat = 64 // canvas Settings.dc.html: 云端 AI card
    static let shareTop: CGFloat = 10 // canvas Settings.dc.html: 云端能看到 caption
    static let shareChip: CGFloat = 40 // canvas Settings.dc.html: share chips
    static let shareColumns = 4 // canvas Settings.dc.html: four chips
    static let shareMark: CGFloat = 13 // canvas Settings.dc.html: chip check and cross
    static let toneWidth: CGFloat = 120 // canvas Settings.dc.html: 温和 / 直接 segmented control
    static let keyButtonsTop: CGFloat = 16 // canvas Settings.dc.html: 粘贴 / 保存 row
    static let pasteShare: CGFloat = 1.0 / 3.0 // canvas Settings.dc.html: 1fr / 2fr buttons
    static let linkIcon: CGFloat = 12 // canvas Settings.dc.html: 去 DeepSeek 申请 arrow
    static let keyPrefix = 3 // SPEC §5: shown key start
    static let keySuffix = 4 // SPEC §5: shown key end
    static let keyBullets = 16 // canvas Settings.dc.html: masked key bullets
    // canvas yhu-9/yhu9-Specs.dc.html: 1A+2A+3A 密钥卡、连接态胶囊、验证反馈与独立删除卡
    static let keyMaskBullets = 8 // canvas yhu-9/yhu9-Specs.dc.html: 当前密钥脱敏位数
    static let keyCardPaddingV: CGFloat = 16 // canvas yhu-9/yhu9-Specs.dc.html: 当前密钥卡上下内边距
    static let keyStatusPillHeight: CGFloat = 24 // canvas yhu-9/yhu9-Specs.dc.html: 已连接/密钥无效胶囊高
    static let keyStatusPillInset: CGFloat = 10 // canvas yhu-9/yhu9-Specs.dc.html: 状态胶囊左右内边距
    static let keyStatusIcon: CGFloat = 12 // canvas yhu-9/yhu9-Specs.dc.html: 状态胶囊图标
    static let keyActionRow: CGFloat = 48 // canvas yhu-9/yhu9-Specs.dc.html: 测试连接行高
    static let keyActionIcon: CGFloat = 16 // canvas yhu-9/yhu9-Specs.dc.html: 刷新/清空图标
    static let keyFeedbackIcon: CGFloat = 15 // canvas yhu-9/yhu9-Specs.dc.html: 验证失败警告图标
    static let keyFeedbackVertical: CGFloat = 10 // canvas yhu-9/yhu9-Specs.dc.html: 琥珀反馈条上下内边距
    static let keyDotSize: CGFloat = 6 // canvas yhu-9/yhu9-Specs.dc.html: 三点呼吸直径
    static let keyDotGap: CGFloat = 5 // canvas yhu-9/yhu9-Specs.dc.html: 三点间距
    static let keyDangerCard: CGFloat = 50 // canvas yhu-9/yhu9-Specs.dc.html: 2A 独立删除密钥卡高
    static let keyInputTrailing: CGFloat = 8 // canvas yhu-9/yhu9-Specs.dc.html: 输入框右侧留给清空钮
    static let keyHeaderGap: CGFloat = 10 // canvas yhu-9/yhu9-Specs.dc.html: 更换态顶部旧尾号底距

    // Amount sheets
    static let amountVertical: CGFloat = 14 // canvas SettingsMore.dc.html: amount box padding
    static let chipsTop: CGFloat = 12 // canvas SettingsMore.dc.html: chips and split bar top
    static let savingShareChips = [10, 15, 20, 25, 30] // canvas yhu-7/yhu7-Specs.dc.html: 新版先攒半屏快捷比例芯片
    static let savingShareMin = 1 // SavingRule.share 下限
    static let savingShareMax = 90 // SavingRule.share 上限

    // 添加账户 / 编辑账户
    static let typeTile: CGFloat = 64 // canvas SettingsMore.dc.html: type grid tile
    static let typeIcon: CGFloat = 22 // canvas SettingsMore.dc.html: type icon
    static let typeColumns = 3 // canvas SettingsMore.dc.html: type grid
    static let nameField: CGFloat = 48 // canvas SettingsMore.dc.html: account name field
    static let balanceBox: CGFloat = 64 // canvas SettingsMore.dc.html: balance box
    static let balanceTop: CGFloat = 10 // canvas SettingsMore.dc.html: balance box top and padding

    // 首次打开
    static let progressGap: CGFloat = 6 // canvas Onboard.dc.html: progress segments
    static let progressHeight: CGFloat = 4 // canvas Onboard.dc.html: progress segments
    static let progressTrailing: CGFloat = 56 // canvas Onboard.dc.html: progress right margin
    static let titleSide: CGFloat = 24 // canvas Onboard.dc.html: title padding
    static let buttonBottom: CGFloat = 44 // canvas Onboard.dc.html: primary button above the bottom edge
    static let onboardScrollClearance: CGFloat = 114 // 产品问题 · 批次 B: scrolled accounts clear 开始用余白 (button 50 + 44 below + 20 gap)
    static let onboardChoiceScrollClearance: CGFloat = 196 // canvas yhu-7/yhu7-Specs.dc.html: 首期先攒分段出现时底部滚动留白
    static let incomeBox: CGFloat = 62 // canvas Onboard.dc.html: 每月到手 box
    static let savingBorder: CGFloat = 2 // canvas Onboard.dc.html: focused 先攒 box
    static let caretHeight: CGFloat = 22 // canvas Onboard.dc.html: amount caret
    static let accountTile: CGFloat = 96 // canvas Onboard.dc.html: account tiles
    static let accountGap: CGFloat = 10 // canvas Onboard.dc.html: account grid gap
    static let badge: CGFloat = 22 // canvas Onboard.dc.html: check badge
    static let badgeIcon: CGFloat = 12 // canvas Onboard.dc.html: check badge glyph
    static let dash: [CGFloat] = [5, 4] // canvas Onboard.dc.html: dashed 其他账户 border
    static let onboardColumns = 2 // canvas Onboard.dc.html: account grid
    static let problemIcon: CGFloat = 14 // canvas 产品问题 · 批次 B（B3）: error-warning glyph before a row's reason
    static let problemDimmed = 0.4 // canvas 产品问题 · 批次 B（B3）: primary key while a row is marked
    static let onboardColumnsLarge = 1 // canvas 产品问题 · 批次 B（B2）: account grid from AX1
    static let balanceNameRow: CGFloat = 56 // canvas 产品问题 · 批次 B（B2）: 改余额 sheet name row
    // canvas 产品问题 · 批次 B（B2）: 改余额 sheet number, 26/32 semibold rounded
    static let balanceNumber = DS.TextStyle(size: 26, lineHeight: 32, weight: .semibold, tracking: -0.5, family: .num, relativeTo: .title, monospacedDigit: true)

    // canvas Settings.dc.html: 固定收支 monthly total
    static let total = DS.TextStyle(size: 30, lineHeight: 36, weight: .semibold, tracking: -0.5, family: .num, relativeTo: .largeTitle, monospacedDigit: true)
    // canvas SettingsMore.dc.html: amount sheets
    static let amount = DS.TextStyle(size: 28, lineHeight: 34, weight: .semibold, tracking: -0.5, family: .num, relativeTo: .title, monospacedDigit: true)
    // canvas Settings.dc.html: +N marks
    static let more = DS.TextStyle(size: 10, lineHeight: 12, weight: .semibold, tracking: 0, family: .num, relativeTo: .caption2, monospacedDigit: true)
    // canvas Settings.dc.html: DeepSeek key field
    static let key = DS.TextStyle(size: 16, lineHeight: 22, weight: .regular, tracking: 1, family: .num, relativeTo: .body, monospacedDigit: true)
    // canvas SettingsMore.dc.html: HK$ symbol
    // canvas SettingsMore.dc.html: icon picker monogram
    // canvas Onboard.dc.html: step titles
    static let onboardTitle = DS.TextStyle(size: 28, lineHeight: 36, weight: .semibold, tracking: -0.3, family: .text, relativeTo: .largeTitle, monospacedDigit: false)
    // canvas Onboard.dc.html: account tile name
    static let tileName = DS.TextStyle(size: 15, lineHeight: 20, weight: .medium, tracking: 0, family: .text, relativeTo: .subheadline, monospacedDigit: false)
}

@MainActor enum SettingsRenderCounts {
    #if DEBUG
    private static let enabled = ProcessInfo.processInfo.arguments.contains("-YubaiLogSettingsRenderCounts")
    private static let logger = Logger(subsystem: "app.yubai.personal", category: "SettingsRenderCounts")
    private static var counts: [String: Int] = [:]
    #endif

    static func hit(_ part: String) {
        #if DEBUG
        guard enabled else { return }
        counts[part, default: 0] += 1
        logger.notice("\(part, privacy: .public)=\(counts[part, default: 0], privacy: .public)")
        #endif
    }
}
