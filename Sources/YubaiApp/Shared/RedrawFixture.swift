import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// 旧页面重画 · 第一轮: `-YubaiRedrawFixture {Board}` opens one canvas board with exactly its data.
/// Dark boards also pass `-YubaiTheme dark`. Nothing reads or writes the person's ledger, nothing goes out.
enum RedrawFixture: String, CaseIterable {
    case lock = "Lock", lockFail = "Lock-Fail", lockLocked = "Lock-Locked", lockDark = "Lock-Dark"
    case restore = "Restore"
    case versions = "Versions", versionsConfirm = "Versions-Confirm", versionsRestoring = "Versions-Restoring", versionsAX = "Versions-AX"
    case triage = "Triage", triageSource = "Triage-Source", triageCoffee = "Triage-Coffee", triageNone = "Triage-None"
    case triageLast = "Triage-Last", triageDark = "Triage-Dark"
    case plan = "Plan", planFilled = "Plan-Filled", planFilledMore = "Plan-Filled-More", planDay = "Plan-Day"
    case planIncome = "Plan-Income", planIncomeMore = "Plan-Income-More", planEdit = "Plan-Edit", planDiscard = "Plan-Discard"
    case planBrand = "Plan-Brand", planIcon = "Plan-Icon"
    case recurring = "Recurring", recurringEmpty = "Recurring-Empty"
    case receipt = "Receipt", receiptPicked = "Receipt-Picked", receiptMerged = "Receipt-Merged", receiptReading = "Receipt-Reading"
    case receiptFail = "Receipt-Fail", receiptNetFail = "Receipt-NetFail", receiptNoAI = "Receipt-NoAI", receiptDark = "Receipt-Dark"
    case receiptCamera = "Receipt-Camera"
    /// Not boards: the home page first, then the sheet opens with its real reveal (recordings, render counts).
    case planReveal = "Plan-Reveal", receiptReveal = "Receipt-Reveal"

    static let current: RedrawFixture? = {
        #if DEBUG
        return EntryFixture.argument("-YubaiRedrawFixture").flatMap(RedrawFixture.init(rawValue:))
        #else
        return nil
        #endif
    }()

    /// The boards' 今天 (the triage bill is from 11月28日, the versions run back to it; 固定收支's list is on 12月3日).
    var now: Date { Dates.parse(isRecurring ? "2026-12-03 09:00:00" : "2026-11-30 16:00:00")! }

    var isLock: Bool { [.lock, .lockFail, .lockLocked, .lockDark].contains(self) }
    var isVersions: Bool { [.versions, .versionsConfirm, .versionsRestoring, .versionsAX].contains(self) }
    var isTriage: Bool { [.triage, .triageSource, .triageCoffee, .triageNone, .triageLast, .triageDark].contains(self) }
    var isPlan: Bool { rawValue.hasPrefix("Plan") }
    var isReceipt: Bool { rawValue.hasPrefix("Receipt") }
    var isRecurring: Bool { self == .recurring || self == .recurringEmpty }
    var revealsLive: Bool { self == .planReveal || self == .receiptReveal }

    var lockFeedback: LockFeedback? { self == .lockFail ? .notRecognized : nil }
    /// The boards draw a Face ID phone; -Locked and -Dark after the sensor locked out.
    var lockBiometry: LockBiometryState { LockBiometryState(kind: .face, lockedOut: self == .lockLocked || self == .lockDark) }

    var typeSize: DynamicTypeSize? { self == .versionsAX ? .accessibility1 : nil }

    static let unreadableReason = "格式损坏或版本不兼容 · 原文件已保留"

    /// C1-Versions: three days of versions, newest first. Only the time and the operation are shown.
    var recoveries: [Recovery] {
        let rows: [(String, String)] = [
            ("2026-11-30 14:32", "记一笔"), ("2026-11-30 11:05", "导入整理"), ("2026-11-30 09:12", "改账单"),
            ("2026-11-29 22:40", "按商户整理"), ("2026-11-29 18:03", "记一笔"), ("2026-11-29 08:30", "每周来信"),
            ("2026-11-28 21:15", "删除"), ("2026-11-28 12:00", "记一笔"),
        ]
        return rows.enumerated().map { index, row in
            let date = Dates.parse(row.0)!
            let stamp = Int64(date.timeIntervalSince1970 * 1000)
            let name = "\(stamp)-fixture\(index)-\(row.1)"
            return Recovery(url: URL(fileURLWithPath: "/dev/null/\(name).json.gz"), date: date, name: name)
        }
    }

    /// The version the confirm sheet is open for.
    var confirmTarget: Recovery? {
        switch self {
        case .versionsConfirm: recoveries[1]
        case .versionsRestoring: recoveries[3]
        default: nil
        }
    }

    // MARK: 整理分类

    /// orderedCategories' first nine on the boards, then more behind 全部.
    static let categories = ["餐饮", "购物", "交通", "日用", "娱乐", "咖啡", "买菜", "居住", "医疗", "宠物", "数码", "订阅"]
    var triageGuess: String? { self == .triageNone ? nil : "餐饮" }
    var triageChoice: String? { self == .triageCoffee ? "咖啡" : nil }
    var triageShowsSource: Bool { self == .triageSource }
    /// Zero-based position in the 29: 3 / 29, or the last one.
    var triageIndex: Int { self == .triageLast ? 28 : 2 }

    func makeLedger() -> (ledger: Ledger, triage: [UUID]) {
        let bank = Account(name: "招行储蓄卡", balance: 1_200_000, at: Dates.parse("2026-10-01")!)
        var ledger = Ledger()
        ledger.accounts = [bank]
        ledger.preferences.onboardingComplete = true
        ledger.updatedAt = now
        // 医疗 has no name rule of its own; the board draws it with the 药箱.
        ledger.categories = Self.categories.map { $0 == "医疗" ? Category($0, "cross.case") : Category($0) }
            + [Category("其他支出"), Category("工资", income: true), Category("其他收入", income: true)]
        ledger.preferences.categoryOrder = Self.categories
        if isPlan { seedPlans(&ledger, bank: bank.id) }
        if self == .recurring { seedRecurring(&ledger, bank: bank.id) }
        guard isTriage else { return (ledger, []) }
        var ids: [UUID] = []
        for _ in 0..<29 {
            // All drawn as the same bill: whichever is third (or last) shows 11月28日 12:03.
            let date = Dates.parse("2026-11-28 12:03:00")!
            var entry = Entry(date: date, amount: 3_650, accountID: bank.id, title: "美团外卖")
            entry.note = "美团外卖 瑞幸咖啡（国贸店）"
            entry.source = "导入"
            ledger.entries.append(entry)
            ids.append(entry.id)
        }
        return (ledger, ids)
    }
}

// MARK: 固定收支 (第二轮)

extension RedrawFixture {
    /// C1-Plan-Edit's 房租: every quarter from 3月15日, paid automatically from 招行储蓄卡.
    static let editedPlanID = UUID(uuidString: "C1C1C1C1-0000-4000-8000-000000000001")!

    var opensPlanEditor: Bool { isPlan }
    var editsPlan: Bool { self == .planEdit || self == .planDiscard }

    fileprivate func seedPlans(_ ledger: inout Ledger, bank: UUID) {
        if editsPlan {
            var plan = Plan(title: "房租", amount: 420_000, dueDate: Dates.parse("2027-03-15")!, frequency: .quarterly, category: "居住")
            plan.id = Self.editedPlanID
            plan.accountID = bank
            plan.autoPay = true
            plan.autoPaySince = Dates.parse("2026-11-01")
            ledger.plans = [plan]
        }
        // 认出品牌 / 选图标: 会员订阅 with its 循环 icon.
        if self == .planBrand || self == .planIcon { ledger.categories.append(Category("会员订阅", "repeat")) }
        // Arrival confirmation is on: a monthly salary saved here becomes the payday anchor (C1-Plan-Income-More).
        if self == .planIncomeMore { ledger.paydayConfirmSince = Dates.parse("2026-12-15") }
    }

    /// What the board shows typed in or picked, over the form as it opens.
    func adjustPlanForm(_ form: inout FixedFlowForm) {
        guard isPlan else { return }
        if !editsPlan { form.monthlyDay = 15 }
        switch self {
        case .planFilled, .planFilledMore, .planDay:
            form.title = "房租"; form.amount = "4200"; form.category = "居住"
            if self == .planFilledMore { form.autoPay = true }
        case .planIncome, .planIncomeMore:
            form.inflow = true; form.title = "工资"; form.amount = "15000"; form.category = "工资"
            if self == .planIncomeMore { form.intoFixedSavings = true }
        case .planEdit, .planDiscard:
            form.amount = "4500"
        case .planBrand, .planIcon:
            form.title = "Netflix"; form.amount = "68"; form.category = "会员订阅"; form.monthlyDay = 20
            // 选图标 shows Netflix picked; 认出品牌 has it from the name.
            if self == .planIcon { form.iconSlug = "netflix" }
        default: break
        }
    }

    var planMoreOpen: Bool? {
        switch self {
        case .planFilledMore, .planIncomeMore, .planEdit, .planDiscard: true
        case .plan, .planFilled, .planDay, .planIncome, .planBrand, .planIcon: false
        default: nil
        }
    }

    var planExpansion: FixedFlowExpansion? { self == .planDay ? .day : nil }

    /// C1-Recurring: five monthly plans, four paid from accounts the board names, 工资 coming in.
    fileprivate func seedRecurring(_ ledger: inout Ledger, bank: UUID) {
        let card = Account(name: "信用卡", kind: .credit, balance: 0, at: Dates.parse("2026-10-01")!)
        let alipay = Account(name: "支付宝", kind: .cash, balance: 300_000, at: Dates.parse("2026-10-01")!)
        ledger.accounts += [card, alipay]
        ledger.categories += [Category("会员订阅", "repeat"), Category("运动")]
        let rows: [(String, Int64, Int, UUID, Bool, String)] = [
            ("iCloud", 2_100, 5, bank, false, "会员订阅"), ("工资", 1_500_000, 10, bank, true, "工资"),
            ("房租", 420_000, 15, bank, false, "居住"), ("Netflix", 6_800, 20, card.id, false, "会员订阅"),
            ("健身房", 29_900, 1, alipay.id, false, "运动"),
        ]
        ledger.plans = rows.map { title, amount, day, account, inflow, category in
            var plan = FixedFlows.newPlan(FixedFlowDraft(title: title, amount: amount, frequency: .monthly, monthlyDay: day,
                                                         firstDate: now, inflow: inflow, category: category, accountID: account), now: now)
            plan.autoPaySince = nil
            return plan
        }
    }
}

// MARK: 拍小票 (第二轮)

struct ReceiptFixtureSeed {
    struct Line { let draft: ReceiptTextParser.Draft; let category: String }
    let shop: String
    let lines: [Line]
    let selected: Set<Int>
    let mode: ReceiptEntryMode
    let shopCategory: String
    let reading: Bool
    let failure: ReceiptFailure?
}

extension RedrawFixture {
    /// 全家便利店, 11月28日: five rows, all expenses.
    var receiptSeed: ReceiptFixtureSeed? {
        guard isReceipt, self != .receiptNoAI, self != .receiptCamera else { return nil }
        let day = Dates.parse("2026-11-28 12:03:00")!
        let rows: [(String, Int64, String)] = [("鲜牛奶 950ml", 1_290, "买菜"), ("全麦吐司", 980, "买菜"), ("抽纸 3 包", 1_590, "日用"),
                                               ("冰美式", 1_800, "咖啡"), ("关东煮", 2_990, "餐饮")]
        let failure: ReceiptFailure? = switch self {
        case .receiptFail: .photo("没认出金额")
        case .receiptNetFail: .request("没连上 AI")
        default: nil
        }
        let read = self != .receiptReading && failure == nil
        return ReceiptFixtureSeed(shop: "全家便利店",
                                  lines: read ? rows.map { .init(draft: .init(date: day, amount: $0.1, title: $0.0), category: $0.2) } : [],
                                  selected: self == .receiptPicked ? [0, 1, 2, 4] : Set(0..<5),
                                  mode: self == .receiptMerged ? .merged : .separate, shopCategory: "日用",
                                  reading: self == .receiptReading, failure: failure)
    }

    /// 还能花 before these rows: the boards show 1,129.50 after 86.50.
    var receiptAvailableBefore: Int64? { isReceipt ? 121_600 : nil }

    /// The drawn paper the reading and failing boards show, as the photo.
    @MainActor var receiptPhoto: Data? {
        guard [.receiptReading, .receiptFail, .receiptNetFail].contains(self) else { return nil }
        #if os(iOS)
        let renderer = ImageRenderer(content: ReceiptFixturePaper())
        renderer.scale = 3
        return renderer.uiImage?.pngData()
        #else
        return nil
        #endif
    }
}

/// canvas C1-Receipt-Reading's paper: eight grey lines on a 250 × 304 slip.
private struct ReceiptFixturePaper: View {
    var body: some View {
        VStack(alignment: .leading, spacing: RedrawSpec.receiptFixtureLineGap) {
            ForEach(RedrawSpec.receiptFixtureLines.indices, id: \.self) { index in
                Capsule().fill(DS.Color.separator)
                    .frame(width: RedrawSpec.receiptFixtureWide * RedrawSpec.receiptFixtureLines[index],
                           height: RedrawSpec.receiptFixtureLine)
            }
            Spacer(minLength: .zero)
        }
        .padding(.top, RedrawSpec.receiptFixtureLineGap).padding(.horizontal, RedrawSpec.receiptFixtureInset)
        .frame(width: RedrawSpec.receiptFixtureWide, height: RedrawSpec.receiptFixtureTall, alignment: .topLeading)
        .background(DS.Color.raised)
    }
}

/// The -AX boards: the whole app at the drawn type size.
struct RedrawFixtureTypeSize: ViewModifier {
    let size: DynamicTypeSize?

    func body(content: Content) -> some View {
        if let size { content.dynamicTypeSize(size) } else { content }
    }
}
