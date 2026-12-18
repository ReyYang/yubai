import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

enum EntryDrawer: Equatable {
    case purpose, subcategory, calendar, source, destination, more, split, lend

    /// Lists that pop out of a pill above the sheet; only one is open at a time.
    var isPopover: Bool { [.calendar, .source, .destination, .more, .lend].contains(self) }
    /// The pill a list pops out of: 借给谁 rises from ··· like the list it was picked in.
    var anchor: EntryDrawer { self == .lend ? .more : self }
}

/// The two accounts of a 转账 read back, its nature and whether it was 存入. While the draft keeps
/// both accounts an edited bill saves exactly as it was; picking another account decides afresh.
struct EntryKeptRoute: Equatable {
    let accountID: UUID?
    let destinationID: UUID?
    let nature: Nature
    let intoFixedSavings: Bool
    /// nil: a copy (再记一笔), which decides 存入 by its accounts like any new bill.
    let deposit: Bool?
}

struct EntrySheetDraft: Equatable {
    /// 支出, 收入 or 转账. A draft never holds `.deposit`: 存入 is a 转账 the route decides (`keptRoute` or the accounts).
    var type: EntryType = .expense
    var expression = EntryAmountExpression()
    var purpose = ""
    var category: String?
    var subcategory: String?
    var accountID: UUID?
    var destinationID: UUID?
    var date = Dates.now
    var screenshot: Data?
    var repeatMonthly = false
    var exception: EntryException?
    var incomeNextCycle = false
    var personalShare = ""
    var originalNature: Nature?
    var recoveryParticipants: [RecoveryParticipant]?
    var relatedEntryID: UUID?
    var intoFixedSavings = false
    var savingsSide: SavingsSide? = nil
    var keptRoute: EntryKeptRoute?
    /// The person picked a 从 or 到 account in this sheet; until then an edited 转账 replays its own route.
    var routeTouched = false
    /// Canvas Q-Lend 借出：借给谁。Set, the bill saves as a lend and needs no category.
    var lendTo: String?

    var nature: Nature {
        if let originalNature { return originalNature }
        switch type {
        case .expense: return .expense
        case .income: return .income
        case .transfer: return .transfer
        case .deposit: return .investBuy
        }
    }
    var isRoute: Bool { type == .transfer || type == .deposit }
    /// The tab that shows this draft: 存入 is a 转账 into a savings account.
    var tab: EntryType { type == .deposit ? .transfer : type }

    /// Reads any `.deposit` in as a 转账 that stays 存入 while its two accounts stay.
    mutating func adoptDepositType() {
        guard type == .deposit else { return }
        type = .transfer
        keptRoute = EntryKeptRoute(accountID: accountID, destinationID: destinationID, nature: .investBuy,
                                   intoFixedSavings: intoFixedSavings, deposit: true)
    }
    var hasContent: Bool { !expression.isEmpty || !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init() {}

    static func dayLabel(for date: Date, now: Date) -> String {
        let day = Dates.day(date)
        if day == Dates.day(now) { return "今天" }
        if day == Dates.day(Dates.addDays(-1, to: now)) { return "昨天" }
        if day == Dates.day(Dates.addDays(-2, to: now)) { return "前天" }
        let parts = Dates.calendar.dateComponents([.month, .day], from: day)
        return "\(parts.month ?? 1)月\(parts.day ?? 1)日"
    }

    init(prefill: QuickEntryPrefill, ledger: Ledger) {
        let nature = prefill.nature ?? .expense
        let deposit = nature == .investBuy || (nature == .transfer && prefill.intoFixedSavings)
        type = nature.paired ? .transfer : nature.inflow ? .income : .expense
        switch nature {
        case .expense, .income, .investBuy, .transfer: break
        default: originalNature = nature
        }
        if let category = prefill.category, !Classification.isPending(category), !isRoute {
            let assignment = ledger.categoryAssignment(category: category, subcategory: prefill.subcategory, income: nature.categoryIncome)
            self.category = assignment.category
            subcategory = assignment.subcategory
        }
        accountID = prefill.accountID
        destinationID = prefill.otherAccountID
        intoFixedSavings = prefill.intoFixedSavings
        savingsSide = prefill.copiedEntry?.savingsSide
            ?? (prefill.fromReserve ? .savings : nil)
        // A 转账 read back keeps how it was saved while its accounts stay; a fresh 存入 prefill stays 存入.
        if nature.paired || deposit {
            keptRoute = EntryKeptRoute(accountID: accountID, destinationID: destinationID, nature: nature,
                                       intoFixedSavings: prefill.intoFixedSavings,
                                       deposit: deposit || prefill.copiedEntry != nil ? deposit : nil)
        }
        exception = prefill.fromReserve ? .reserve : nil
        date = prefill.date ?? Dates.now
        relatedEntryID = prefill.relatedEntryID
        purpose = prefill.purpose ?? ""
        screenshot = prefill.screenshot
        expression = EntryAmountExpression(cents: prefill.amount ?? 0)
        if let entry = prefill.copiedEntry {
            if let pending = entry.pendingRecovery {
                exception = pending == .split ? .split : .reimbursement
            }
            recoveryParticipants = entry.recoveryParticipants
            if let share = entry.personalExpense { personalShare = Money.input(share) }
            incomeNextCycle = entry.countsFromCycleStart != nil
        }
    }
}

/// Which way the money goes and which category is picked: what decides whether 记下 needs a category.
struct EntryCategoryState: Equatable {
    let route: Bool
    let nature: Nature
    let category: String?

    init(_ draft: EntrySheetDraft) {
        route = draft.isRoute
        nature = draft.nature
        category = draft.category
    }
}

@MainActor @Observable final class EntrySheetViewModel: Identifiable {
    let id = UUID()
    @ObservationIgnored private weak var store: AppStore?
    private var fixtureLedger: Ledger
    let settled: Bool
    let isPrefilled: Bool
    let fixtureNow: Date?
    let editingID: UUID?
    let categoryOnly: Bool
    /// 整理分类's 全部: the panel only hands the pick back; the triage page saves it with its own button.
    @ObservationIgnored var onPick: ((CategoryAssignment) -> Void)?
    var draft: EntrySheetDraft
    var drawer: EntryDrawer? {
        didSet { if drawer != oldValue { shareKeypad = nil } }
    }
    /// 个人实付 while the split panel is open: the keypad types here, and the first key replaces what was there.
    private(set) var shareKeypad: EntryKeypad?
    var shareText: String { shareKeypad?.groupedText ?? draft.personalShare }
    var categoryPanel = false
    /// 分类管理 pushed over the panel; the draft stays.
    var managingCategories = false
    /// The category row whose subcategories are open in the panel.
    var expandedCategory: String?
    /// 记下 was pressed without a category: the row keeps its amber ring until one is picked.
    var needsCategory = false
    var amountPulse = 0
    var suggestion: CategoryAssignment?
    var effect: EntryEffect?
    /// 算作存入: what this cycle will have saved once this transfer lands.
    var depositedThisCycle: Int64?
    /// 编辑账单 · 记完余额: each account's balance right after this bill as the draft stands. Only the
    /// balance line reads it; a new bill never has one.
    var balanceAfter: [BalanceAfterEntry.Line] = []
    var categoryPulse = 0
    /// 借出: 还能花 before and after, worked out like the other effects.
    var lendEffect: EntryLendEffect?
    var failure: String?
    /// YHU-34: what 记下 asks before writing a new bill, and the answers given so far for this draft.
    var saveQuestion: EntrySaveQuestion?
    @ObservationIgnored private var overpaymentConfirmed = false
    @ObservationIgnored private var heldInCheckedBalance: Bool?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var cachedCategoryCounts: (revision: UInt64, ledgerID: UUID, nature: Nature, counts: [String: Int])?
    private var fixtureBaseline: EntrySheetDraft?
    var fixtureTopCategories: [String] = []
    var routeShowsBalance = false
    var fixtureDayLabel: String?
    var fixtureRepeatDay: Int?
    var fixtureSplitNames: [String] = []
    private(set) var didSave = false
    /// Set while the sheet animates away, so 记一笔 tapped in that moment opens a fresh sheet instead of being ignored.
    @ObservationIgnored var leaving = false
    @ObservationIgnored private var shouldReplacePrefill = false
    /// An edited bill's direction and category as it opened: untouched 待整理 may be saved as it was.
    @ObservationIgnored private var initialCategory: EntryCategoryState?
    /// What `suggestion` was guessed from; a suggestion for other words is never saved.
    @ObservationIgnored private var suggestionSource: String?
    /// This edit changed the direction or the category at least once; 待整理 then has to be picked again.
    private(set) var categoryTouched = false
    /// An imported bill's own 备注 from the statement, shown read-only under 用途 while editing it.
    private(set) var sourceNote: String?
    /// The photo a 截图记 bill was read from; 更多 lists 截图 while editing such a bill.
    private(set) var receiptPhoto: Attachment?
    /// The full-screen photo is open over the sheet.
    var viewingPhoto = false

    init(store: AppStore, prefill: QuickEntryPrefill?, editingID: UUID? = nil, categoryOnly: Bool = false) {
        self.store = store
        fixtureLedger = Ledger()
        settled = false
        isPrefilled = prefill != nil
        fixtureNow = store.overviewFixture?.now ?? store.settingsFixture?.now ?? HomeFixture.current?.now
        self.editingID = editingID
        self.categoryOnly = categoryOnly
        categoryPanel = categoryOnly
        shouldReplacePrefill = editingID != nil
        if editingID != nil, let entry = prefill?.copiedEntry {
            let note = EntryNotePresentation.importedNote(entry).trimmingCharacters(in: .whitespacesAndNewlines)
            sourceNote = note.isEmpty || note == entry.ownTitle ? nil : note
            receiptPhoto = store.ledger.current.receiptPhoto(of: entry)
        }
        if let prefill {
            draft = EntrySheetDraft(prefill: prefill, ledger: store.ledger.current)
            if let participants = prefill.copiedEntry?.recoveryParticipants {
                fixtureSplitNames = ["我"] + participants.map(\.name)
            }
        } else if let retained = store.entry.retainedEntryDraft?.draft(lifetime: EntrySpec.draftLifetime) {
            draft = retained
        } else {
            draft = EntrySheetDraft()
            draft.date = HomeFixture.current?.now ?? Dates.now
            draft.type = store.entry.lastEntryType == .deposit ? .transfer : store.entry.lastEntryType
            if store.ledger.current.visibleAccounts.contains(where: { $0.id == store.entry.lastEntryAccountID && !$0.archived }) {
                draft.accountID = store.entry.lastEntryAccountID
            }
        }
        draft.adoptDepositType()
        if editingID == nil, prefill?.copiedEntry != nil, let kept = draft.keptRoute {
            // 再记一笔 is a new bill: 存入 or not follows its accounts.
            draft.keptRoute = EntryKeptRoute(accountID: kept.accountID, destinationID: kept.destinationID, nature: kept.nature,
                                             intoFixedSavings: kept.intoFixedSavings, deposit: nil)
        }
        initialCategory = editingID == nil ? nil : EntryCategoryState(draft)
        if categoryOnly, let selected = draft.category,
           ledger.orderedCategories(income: draft.nature.categoryIncome)
            .first(where: { $0.name == selected })?.subcategories.isEmpty == false {
            expandedCategory = selected
        }
        normalizeAccounts()
        // Filled before the sheet shows, so the row does not pop in and push the layout down.
        balanceAfter = Self.balancePreview(editingID: editingID, input: input(category: selectedCategory), in: ledger, now: now) ?? []
    }

    init(fixtureLedger: Ledger, draft: EntrySheetDraft, now: Date, editingID: UUID? = nil) {
        store = nil
        self.fixtureLedger = fixtureLedger
        self.draft = draft
        settled = true
        isPrefilled = false
        fixtureNow = now
        self.editingID = editingID
        categoryOnly = false
        self.draft.adoptDepositType()
        initialCategory = editingID == nil ? nil : EntryCategoryState(self.draft)
        fixtureBaseline = self.draft
        normalizeAccounts()
        effect = input(category: selectedCategory).flatMap { EntrySaveMapper.effect(for: $0, in: fixtureLedger, now: now) }
        balanceAfter = Self.balancePreview(editingID: editingID, input: input(category: selectedCategory), in: fixtureLedger, now: now) ?? []
    }

    var ledger: Ledger { store?.ledger.current ?? fixtureLedger }
    var now: Date { fixtureNow ?? Dates.now }
    var hasReceipt: Bool { draft.screenshot != nil }
    var hidesKeypad: Bool { drawer == .purpose || drawer == .subcategory }
    var canRepeat: Bool {
        guard editingID == nil, draft.lendTo == nil else { return false }
        return draft.originalNature == nil && (draft.type == .income || draft.type == .expense ||
            (savesAsDeposit && account(draft.destinationID)?.kind == .investment))
    }
    var money: Int64 { draft.expression.evaluatedCents ?? 0 }
    /// 存入: cash or a bank account into an investment (savings) account. A bill read back keeps
    /// how it was saved until one of its two accounts changes. Credit, 借出待收 or investment to
    /// investment stay a plain 转账.
    var savesAsDeposit: Bool {
        guard draft.isRoute else { return false }
        if let deposit = keptRouteHit?.deposit { return deposit }
        guard draft.originalNature == nil else { return false }
        guard let source = account(draft.accountID), let destination = account(draft.destinationID) else { return false }
        return (source.kind == .cash || source.kind == .bank) && destination.kind == .investment
    }
    /// The kept route, until the person picks another 从 or 到 account.
    var keptRouteHit: EntryKeptRoute? {
        guard draft.isRoute, !draft.routeTouched, let kept = draft.keptRoute else { return nil }
        return kept
    }

    /// An edited 转账 whose accounts were left alone saves its own nature, second account (even none)
    /// and 存入 mark exactly as they were, so its plan and refund links stay.
    var replaysRoute: Bool { editingID != nil && keptRouteHit != nil }

    enum InvestmentDirection: Equatable { case buy, redeem }

    var investmentDirection: InvestmentDirection? {
        guard draft.isRoute, let source = account(draft.accountID) else { return nil }
        if draft.originalNature == .investSell && source.holdsCash { return .redeem }
        guard let destination = account(draft.destinationID) else { return nil }
        if source.holdsCash && destination.kind == .investment { return .buy }
        if source.kind == .investment && destination.holdsCash { return .redeem }
        return nil
    }

    var effectiveSavingsSide: SavingsSide {
        if let side = draft.savingsSide { return side }
        switch investmentDirection {
        case .buy: return draft.exception == .reserve ? .savings : .spendable
        case .redeem: return draft.intoFixedSavings ? .savings : .spendable
        case nil: return draft.exception == .reserve ? .savings : .spendable
        }
    }

    private var currentFunds: Funds {
        store?.ledger.funds ?? Finance.funds(ledger, now: now)
    }

    @ObservationIgnored private var fundsBeforeEditCache: (revision: UInt64, day: Date, funds: Funds)?

    /// What the draft's preview starts from. Editing a bill starts from the ledger without it, so the
    /// bill is never counted once as saved and again as typed.
    private var previewFunds: Funds {
        guard let editingID, ledger.entries.contains(where: { $0.id == editingID && $0.deletedAt == nil }) else {
            return currentFunds
        }
        let revision = store?.ledger.ledgerRevision
        let day = Dates.day(now)
        if let revision, let cached = fundsBeforeEditCache, cached.revision == revision, cached.day == day { return cached.funds }
        var before = ledger
        if let index = before.entries.firstIndex(where: { $0.id == editingID }) { before.entries[index].deletedAt = now }
        let funds = Finance.funds(before, now: now)
        if let revision { fundsBeforeEditCache = (revision, day, funds) }
        return funds
    }

    var availableReserveForInvestment: Int64 { previewFunds.fixedSavingsTotal }

    var reserveShortageForInvestment: Bool {
        investmentDirection == .buy && effectiveSavingsSide == .savings && money > 0 && money > availableReserveForInvestment
    }

    var investmentPreviewText: (text: String, warning: Bool)? {
        guard let direction = investmentDirection, money > 0 else { return nil }
        if reserveShortageForInvestment {
            return ("存着不足 · 仅剩 " + Money.text(availableReserveForInvestment, currency: false), true)
        }
        let funds = previewFunds
        switch direction {
        case .buy:
            if effectiveSavingsSide == .savings {
                let after = max(0, availableReserveForInvestment - money)
                return ("存着 " + Money.text(after, currency: false) + " · 还能花不变", false)
            }
            let raw = funds.spendable.rawR - money
            return raw < 0
                ? ("超支 " + Money.text(-raw, currency: false), true)
                : ("还能花 " + Money.text(raw, currency: false), false)
        case .redeem:
            if effectiveSavingsSide == .savings {
                let after = funds.fixedSavingsTotal + money
                return ("存着 " + Money.text(after, currency: false) + " · 还能花不变", false)
            }
            let raw = funds.spendable.rawR + money
            return raw < 0
                ? ("超支 " + Money.text(-raw, currency: false), true)
                : ("还能花 " + Money.text(raw, currency: false), false)
        }
    }

    func selectSavingsSide(_ side: SavingsSide) {
        draft.savingsSide = side
        schedulePreview()
    }

    /// What 记下 needs: an amount, and a category unless the money only moves between accounts.
    /// Editing keeps an untouched 待整理 bill as it was; a changed direction or a cleared category asks again.
    var categoryReady: Bool {
        draft.isRoute || draft.lendTo != nil || draft.relatedEntryID != nil || selectedCategory != nil || (editingID == nil && shownSuggestion != nil)
            || (!categoryTouched && initialCategory?.route == false && initialCategory?.category == nil
                && initialCategory == EntryCategoryState(draft))
    }
    var canSave: Bool { draft.expression.canSave && money > 0 && categoryReady && !reserveShortageForInvestment }
    var splitCount: Int64 { Int64(max(2, fixtureSplitNames.count)) }
    var myShare: Int64 {
        let total = money
        let defaultShare = (total + splitCount - 1) / splitCount
        let entered = try? Money.parse(draft.personalShare)
        return min(total, max(0, entered ?? defaultShare))
    }

    var categories: [YubaiCore.Category] {
        ledger.orderedCategories(income: draft.nature.categoryIncome)
    }
    var topCategories: [YubaiCore.Category] {
        let available = categories
        if let initial = fixtureBaseline, draft.type == initial.type, !fixtureTopCategories.isEmpty {
            return fixtureTopCategories.compactMap { name in available.first { $0.name == name } }
        }
        let currentLedger = ledger
        let counts: [String: Int]
        if let revision = store?.ledger.ledgerRevision,
           let cached = cachedCategoryCounts,
           cached.revision == revision,
           cached.ledgerID == currentLedger.id,
           cached.nature == draft.nature {
            counts = cached.counts
        } else {
            let computed = currentLedger.activeEntries.reduce(into: [String: Int]()) { counts, entry in
                guard entry.nature == draft.nature else { return }
                counts[entry.category, default: 0] += 1
            }
            if let revision = store?.ledger.ledgerRevision {
                cachedCategoryCounts = (revision, currentLedger.id, draft.nature, computed)
            }
            counts = computed
        }
        var ranked = available.enumerated().sorted {
            let left = counts[$0.element.name, default: 0], right = counts[$1.element.name, default: 0]
            return left == right ? $0.offset < $1.offset : left > right
        }.map(\.element)
        if let name = draft.category ?? shownSuggestion?.category,
           let selected = ranked.firstIndex(where: { $0.name == name }), selected >= DSLayout.categoryRow - 1 {
            let category = ranked.remove(at: selected)
            ranked.insert(category, at: DSLayout.categoryRow - 2)
        }
        return Array(ranked.prefix(DSLayout.categoryRow - 1))
    }
    var subcategories: [String] {
        categories.first(where: { $0.name == draft.category })?.subcategories ?? []
    }

    func account(_ id: UUID?) -> Account? { ledger.accounts.first { $0.id == id } }
    func accounts(destination: Bool) -> [Account] {
        let original = editingID.flatMap { id in ledger.entries.first { $0.id == id } }?.directionalRoute
        let originalID = destination ? original?.to : original?.from
        let selectedID = destination ? draft.destinationID : draft.accountID
        var pool = EntrySaveMapper.selectableAccounts(in: ledger, keeping: originalID)
        // A 借出 / 收回借款 read back keeps its borrower's 借出待收 on its side, so changing the cash account
        // never swaps the person for an ordinary account.
        let keptID = destination ? draft.keptRoute?.destinationID : draft.keptRoute?.accountID
        // Only while the draft is still a route: a 支出 or 收入 never lands on a 借出待收.
        for id in Set([originalID, keptID].compactMap { $0 }) where draft.isRoute && !pool.contains(where: { $0.id == id }) {
            if let kept = ledger.accounts.first(where: { $0.id == id && $0.kind == .receivable }) { pool.append(kept) }
        }
        return pool.filter { account in
            if account.id == originalID && account.id == selectedID { return true }
            // A lend comes out of cash or a bank card only.
            if draft.lendTo != nil && !destination && account.kind != .cash && account.kind != .bank { return false }
            if destination { return draft.isRoute && account.id != draft.accountID }
            return true
        }
    }

    private func normalizeAccounts() {
        let sources = accounts(destination: false)
        if !sources.contains(where: { $0.id == draft.accountID }) {
            let suggested = ManualBookkeeping.defaultAccount(in: ledger, nature: draft.nature)?.id
            let alternatives = sources.filter { $0.id != draft.destinationID }
            draft.accountID = alternatives.first(where: { $0.id == suggested })?.id
                ?? alternatives.first?.id ?? sources.first?.id
        }
        // An edited one-sided record (imported 申购, 还款…) gets no second account it never had.
        guard draft.isRoute, !replaysRoute else { return }
        let destinations = accounts(destination: true)
        if !destinations.contains(where: { $0.id == draft.destinationID }) {
            draft.destinationID = destinations.first?.id
        }
    }
    /// A 调整 opened for editing stays a 调整: it is what a balance check worked out (YHU-34).
    var locksType: Bool { draft.originalNature?.isAdjustment == true }

    func select(_ type: EntryType) {
        guard type != draft.tab, !locksType else { return }
        categoryTouched = true
        needsCategory = false
        draft.type = type
        draft.originalNature = nil
        draft.relatedEntryID = nil
        draft.intoFixedSavings = false
        draft.savingsSide = nil
        draft.keptRoute = nil
        draft.destinationID = nil
        draft.category = nil
        draft.subcategory = nil
        draft.exception = nil
        draft.repeatMonthly = false
        draft.incomeNextCycle = false
        draft.personalShare = ""
        draft.recoveryParticipants = nil
        draft.lendTo = nil
        fixtureSplitNames = []
        suggestion = nil
        drawer = nil
        normalizeAccounts()
    }
    /// A new 支出 whose words pay back a card (还信用卡、还花呗…): the card, so one tap makes it a 信用还款
    /// instead of spending that would also teach the category guesser a wrong habit.
    var repaymentTarget: Account? {
        guard editingID == nil, draft.type == .expense, draft.originalNature == nil, draft.lendTo == nil,
              draft.exception == nil, draft.relatedEntryID == nil else { return nil }
        return ManualBookkeeping.repaymentTarget(for: draft.purpose, in: ledger)
    }

    /// 记成还款: 转账 from a cash account to the card; the amount and words stay.
    func switchToRepayment() {
        guard let card = repaymentTarget else { return }
        let paying = account(draft.accountID).flatMap { $0.holdsCash ? $0.id : nil }
        select(.transfer)
        draft.accountID = paying
            ?? ManualBookkeeping.defaultAccount(in: ledger, nature: .income).flatMap { $0.holdsCash ? $0.id : nil }
            ?? accounts(destination: false).first(where: \.holdsCash)?.id
            ?? draft.accountID
        draft.destinationID = card.id
        draft.routeTouched = true
        normalizeAccounts()
        schedulePreview()
    }

    func select(category: String, subcategory: String? = nil) {
        categoryTouched = true
        draft.category = category
        draft.subcategory = subcategory
        if drawer == .subcategory { drawer = nil }
        suggestion = nil
        needsCategory = false
    }

    /// A tap on a category circle in the sheet: picks it, or clears it when it was already picked.
    func toggle(category: String) {
        if draft.category == category {
            categoryTouched = true
            draft.category = nil
            draft.subcategory = nil
            if drawer == .subcategory { drawer = nil }
        } else {
            select(category: category)
        }
    }

    /// YHU-8 4A: one-tap toggle of a subcategory chip directly below the category circles.
    func toggle(subcategory name: String) {
        categoryTouched = true
        draft.subcategory = draft.subcategory == name ? nil : name
        if drawer == .subcategory { drawer = nil }
    }

    /// YHU-8 4A: inline quick-add of a subcategory under the currently selected category.
    @discardableResult func addSubcategory(_ name: String) -> Bool {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let category = draft.category, !cleaned.isEmpty else { return false }
        let income = draft.nature.categoryIncome
        guard mutateLedger("添加小类", { try CategoryModel.addSubcategory(cleaned, to: category, income: income, in: &$0) }) else {
            return false
        }
        categoryTouched = true
        draft.subcategory = cleaned
        return true
    }

    /// YHU-8 4A / S15: opening「全部」pre-expands the currently selected category when it has subcategories.
    func openCategoryPanel() {
        if drawer != nil { drawer = nil }
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        if let selected = draft.category,
           categories.first(where: { $0.name == selected })?.subcategories.isEmpty == false {
            expandedCategory = selected
        } else {
            expandedCategory = nil
        }
        categoryPanel = true
    }

    /// The panel only picks: a category without subcategories is chosen at once,
    /// one with subcategories opens its row; a subcategory chip chooses and closes.
    func pickInPanel(_ category: YubaiCore.Category) {
        if category.subcategories.isEmpty {
            select(category: category.name)
            dismissCategoryPanel()
        } else {
            expandedCategory = expandedCategory == category.name ? nil : category.name
        }
    }

    func pickInPanel(_ category: String, subcategory: String?) {
        select(category: category, subcategory: subcategory)
        dismissCategoryPanel()
    }

    func toggleDrawer(_ target: EntryDrawer) {
        drawer = drawer == target ? nil : target
    }

    /// 「每月」 only switches; the calendar stays open.
    func toggleRepeat() {
        draft.repeatMonthly.toggle()
        if draft.repeatMonthly { draft.exception = nil }
        fixtureRepeatDay = nil
    }

    /// The ··· list: pick one to set it, pick the current one again to clear it. Either way the list closes.
    func choose(_ exception: EntryException) {
        draft.lendTo = nil
        draft.exception = draft.exception == exception ? nil : exception
        if draft.exception != nil { draft.repeatMonthly = false }
        drawer = nil
    }

    func clearException() {
        draft.exception = nil
        draft.lendTo = nil
        if drawer == .split { drawer = nil }
    }

    /// 借给谁: a name picked or typed. The bill becomes a lend; 从存着出、待报销、待 AA and 每月 go.
    func lend(to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        draft.lendTo = name
        // Q-Lend: only cash or a bank card can lend; a credit card switches to the last one used, else the first.
        if let current = account(draft.accountID), current.kind != .cash && current.kind != .bank,
           let cash = lendingAccount {
            draft.accountID = cash
        }
        draft.exception = nil
        draft.repeatMonthly = false
        needsCategory = false
        drawer = nil
    }

    /// The account a lend moves money from when the picked one cannot lend: the last cash or bank card used, else the first.
    private var lendingAccount: UUID? {
        let cash = accounts(destination: false).filter { $0.kind == .cash || $0.kind == .bank }
        let last = store?.entry.lastEntryAccountID
        return cash.first { $0.id == last }?.id ?? cash.first?.id
    }

    /// Everyone lent to before, with what each still owes (0 once paid back).
    var borrowers: [(name: String, owed: Int64)] {
        let ledger = ledger
        let owed = (store?.ledger.pendingRecoveries ?? PendingRecoveries(in: ledger, now: now)).items.reduce(into: [String: Int64]()) { result, item in
            if case .loan(let person) = item.source { result[person, default: 0] += item.outstanding }
        }
        var seen = Set<String>()
        return ledger.accounts.filter { $0.kind == .receivable }.compactMap { account in
            let name = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            return (name, owed[name] ?? 0)
        }.sorted { $0.owed == $1.owed ? $0.name < $1.name : $0.owed > $1.owed }
    }

    var dayLabel: String {
        fixtureDayLabel ?? EntrySheetDraft.dayLabel(for: draft.date, now: now)
    }

    func setDate(_ value: Date) {
        // The bill's own time of day stays; today never runs ahead of now, or the bill would wait to count.
        let kept = Dates.keepingTime(of: draft.date, on: value)
        draft.date = Dates.calendar.isDate(kept, inSameDayAs: now) && kept > now ? now : kept
        fixtureDayLabel = nil
        drawer = nil
    }

    func selectAccount(_ id: UUID, destination: Bool) {
        if destination {
            draft.destinationID = id
        } else {
            if draft.isRoute && draft.destinationID == id { draft.destinationID = draft.accountID }
            draft.accountID = id
        }
        draft.routeTouched = true
        normalizeAccounts()
        // A 还款 / 借出 / 赎回 moved to other accounts is decided afresh, like any 转账.
        if draft.originalNature?.paired == true, draft.keptRoute != nil { draft.originalNature = nil }
        if !canRepeat { draft.repeatMonthly = false }
        drawer = nil
    }

    func dismissCategoryPanel() {
        expandedCategory = nil
        managingCategories = false
        categoryPanel = false
    }

    /// Category management edits the ledger; a renamed or removed pick follows along.
    @discardableResult func mutateLedger(_ reason: String, _ update: (inout Ledger) throws -> Void) -> Bool {
        // Never an undo snapshot: it would replace a delete's 撤销 with this edit.
        if let store {
            // `update` drops an older whole-ledger snapshot, which would roll this edit back too. The delete bar stays.
            return store.update(reason, recordUndo: false, entryMotion: false, showToast: false, update)
        }
        do { try update(&fixtureLedger); return true }
        catch { failure = error.localizedDescription; return false }
    }

    /// The draft's pick is this category in this direction: names alone repeat across 支出 and 收入.
    func draftUses(category name: String, income: Bool) -> Bool {
        draft.category == name && !draft.isRoute && draft.nature.categoryIncome == income
    }

    /// Bills a category (or one of its subcategories) holds, 最近删除 included: what deleting it moves.
    func entryCount(category name: String, subcategory: String? = nil, income: Bool) -> Int {
        let ledger = ledger
        let byID = Dictionary(uniqueKeysWithValues: ledger.entries.map { ($0.id, $0) })
        return ledger.entries.filter { entry in
            guard entry.nature.categoryIncome == income else { return false }
            let assignment = ledger.normalizedCategory(for: entry, entriesByID: byID)
            return assignment.category == name && (subcategory == nil || assignment.subcategory == subcategory)
        }.count
    }

    /// 删除分类: its bills move to the catch-all; a draft that picked it picks again.
    @discardableResult func deleteCategory(_ name: String, income: Bool) -> Bool {
        let fallback = income ? "其他收入" : "其他支出"
        guard name != fallback,
              mutateLedger("删除分类", { try CategoryModel.merge(name, into: fallback, income: income, in: &$0) }) else { return false }
        if draftUses(category: name, income: income) {
            draft.category = nil
            draft.subcategory = nil
        }
        return true
    }

    /// Reorders the categories on screen. Hidden ones keep their slots in the saved order.
    func reorderVisibleCategories(_ visible: [String], income: Bool) {
        let current = ledger
        let allowed = current.categories.filter { !$0.system && $0.income == income }.map(\.name)
        let allowedSet = Set(allowed)
        var seen = Set<String>()
        let saved = (current.categoryOrder(income: income) + allowed).filter { allowedSet.contains($0) && seen.insert($0).inserted }
        let moving = Set(visible)
        var queue = visible[...]
        var order = saved.map { name in moving.contains(name) ? queue.popFirst() ?? name : name }
        order += queue
        mutateLedger("分类排序") { try CategoryModel.setOrder(order, income: income, in: &$0) }
    }

    private func input(category: CategoryAssignment?) -> EntrySaveInput? {
        guard let accountID = draft.accountID, draft.expression.canSave else { return nil }
        let direction = investmentDirection
        let resolvedSide: SavingsSide? = direction != nil
            ? ((replaysRoute && draft.savingsSide == nil) ? nil : effectiveSavingsSide)
            : nil
        let resolvedException: EntryException? = direction == .buy
            ? (effectiveSavingsSide == .savings ? .reserve : nil)
            : draft.exception
        let resolvedKeepInFixedSavings = direction == .redeem
            ? (effectiveSavingsSide == .savings)
            : draft.intoFixedSavings
        var input = EntrySaveInput(type: savesAsDeposit ? .deposit : draft.type, amountCents: money,
            purpose: draft.purpose, category: category?.category ?? Classification.pendingCategory,
            subcategory: category?.subcategory, accountID: accountID, destinationAccountID: draft.destinationID,
            date: draft.date, repeatMonthly: draft.repeatMonthly && canRepeat, exception: resolvedException,
            incomeNextCycle: draft.incomeNextCycle, personalExpenseCents: myShare, recordedNature: draft.originalNature,
            relatedEntryID: draft.relatedEntryID, keepInFixedSavings: resolvedKeepInFixedSavings,
            savingsSide: resolvedSide, preserveTime: editingID != nil)
        input.keepsRoute = replaysRoute
        if let people = draft.recoveryParticipants,
           people.reduce(Int64(0), { $0 + $1.amount }) == money - myShare {
            input.recoveryParticipants = editingID == nil
                ? people.map { RecoveryParticipant(name: $0.name, amount: $0.amount) }
                : people
        }
        return input
    }

    private var selectedCategory: CategoryAssignment? {
        draft.category.map { CategoryAssignment(category: $0, subcategory: draft.subcategory) }
    }

    /// The words and direction a suggestion is guessed from.
    private var suggestionKey: String {
        draft.purpose.trimmingCharacters(in: .whitespacesAndNewlines) + "|" + draft.nature.rawValue
    }

    /// The suggestion on screen, only while it was guessed from these words and is still a category here.
    var shownSuggestion: CategoryAssignment? {
        guard let suggestion, suggestionSource == suggestionKey,
              categories.contains(where: { $0.name == suggestion.category }) else { return nil }
        return suggestion
    }

    /// Guess at once whenever the words or direction change, so what 记下 saves is what is shown.
    private func refreshSuggestion() {
        let key = suggestionKey
        guard suggestionSource != key else { return }
        let purpose = draft.purpose.trimmingCharacters(in: .whitespacesAndNewlines)
        let needsGuess = !draft.isRoute && editingID == nil && selectedCategory == nil && !purpose.isEmpty
        suggestion = needsGuess ? CategoryGuesser.guess(purpose, nature: draft.nature, date: draft.date, in: ledger) : nil
        suggestionSource = key
    }

    func schedulePreview() {
        previewTask?.cancel()
        refreshSuggestion()
        let ledger = ledger
        let now = now
        let selection = selectedCategory ?? (draft.isRoute ? nil : shownSuggestion)
        let currentInput = input(category: selection)
        let date = draft.date
        // YHU-7: investment buys never offset 本月要存, so skip the legacy「算作存入」preview for them.
        let deposit = savesAsDeposit && editingID == nil && investmentDirection == nil
        let amount = money
        let lend = draft.lendTo.flatMap { person in draft.accountID.map { (person: person, account: $0) } }
        if !deposit, depositedThisCycle != nil { depositedThisCycle = nil }
        if (lend == nil || amount <= 0), lendEffect != nil { lendEffect = nil }
        if (currentInput?.exception == nil && currentInput?.repeatMonthly != true) || amount <= 0, effect != nil { effect = nil }
        let needsEffect = lend == nil && amount > 0 && currentInput != nil && (currentInput?.exception != nil || currentInput?.repeatMonthly == true)
        let needsDeposit = deposit
        let needsLend = lend != nil && amount > 0
        let needsBalance = editingID != nil
        guard needsEffect || needsDeposit || needsLend || needsBalance else {
            if !balanceAfter.isEmpty { balanceAfter = [] }
            return
        }
        let editingID = editingID
        previewTask = Task { [weak self] in
            do { try await Task.sleep(for: EntrySpec.inputDebounce) }
            catch { return }
            let computation = Task.detached(priority: .userInitiated) {
                let deposited = deposit
                    ? EntrySaveMapper.depositedThisCycle(in: ledger, now: now, adding: amount, on: date)
                    : nil
                let lent = lend.flatMap { EntryLendEffect(lending: amount, from: $0.account, to: $0.person, on: date, in: ledger, now: now) }
                let balance = Self.balancePreview(editingID: editingID, input: currentInput, in: ledger, now: now)
                return (lend == nil ? currentInput.flatMap { EntrySaveMapper.effect(for: $0, in: ledger, now: now) } : nil, deposited, lent, balance)
            }
            let (preview, deposited, lent, balance) = await withTaskCancellationHandler {
                await computation.value
            } onCancel: { computation.cancel() }
            guard !Task.isCancelled, let self else { return }
            if self.effect != preview { self.effect = preview }
            if self.depositedThisCycle != deposited { self.depositedThisCycle = deposited }
            if self.lendEffect != lent { self.lendEffect = lent }
            // An amount mid-typing (nil) keeps the last balance instead of blinking out, but only while it is
            // still about the accounts the draft shows.
            let shown: Set<UUID?> = [self.draft.accountID, self.draft.destinationID]
            let next = balance ?? (self.balanceAfter.allSatisfy { shown.contains($0.accountID) } ? self.balanceAfter : [])
            if next != self.balanceAfter { self.balanceAfter = next }
        }
    }

    /// 记完余额 for the draft of a saved bill: nil while the input is not a bill yet (mid-typing), empty when the
    /// bill is gone or the edit cannot be made.
    nonisolated static func balancePreview(editingID: UUID?, input: EntrySaveInput?, in ledger: Ledger, now: Date) -> [BalanceAfterEntry.Line]? {
        guard let editingID else { return [] }
        guard let input else { return nil }
        guard let edited = try? EntrySaveMapper.editedEntry(editingID, input: input, in: ledger, now: now) else { return [] }
        return BalanceAfterEntry.lines(for: edited, in: ledger, now: now)
    }

    func cancelPreview() {
        previewTask?.cancel()
        previewTask = nil
    }

    func pressAmountKey(_ key: String) {
        if drawer == .split { pressShareKey(key); return }
        if shouldReplacePrefill && (key.first?.isNumber == true || key == ".") { draft.expression.reset() }
        shouldReplacePrefill = false
        draft.expression.press(key)
    }

    private func pressShareKey(_ key: String) {
        guard key != "+", key != "−", key != "-" else { return }
        var pad = shareKeypad ?? EntryKeypad()
        pad.press(key)
        // A typed 0 is a real answer (paid it all for a friend); only clearing the keypad goes back to 平分,
        // and then the field shows its empty placeholder again.
        if key == "⌫" && pad.expression == "0" {
            shareKeypad = nil
            draft.personalShare = ""
        } else {
            shareKeypad = pad
            draft.personalShare = pad.amount.map(Money.input) ?? ""
        }
    }

    /// Why 记下 did nothing, so the sheet can point at the row that needs it.
    enum SaveBlock { case amount, category, reserveInsufficient }

    func blockedSave() -> SaveBlock? {
        if !draft.expression.canSave || money <= 0 { return .amount }
        if reserveShortageForInvestment { return .reserveInsufficient }
        if !categoryReady { return .category }
        return nil
    }

    func save() -> Bool {
        guard !didSave else { return false }
        switch blockedSave() {
        case .amount:
            amountPulse &+= 1
            AccessibilityNotification.Announcement("先输入金额").post()
            return false
        case .reserveInsufficient:
            amountPulse &+= 1
            AccessibilityNotification.Announcement("存着不足，仅剩 " + Money.text(availableReserveForInvestment, currency: false)).post()
            return false
        case .category:
            needsCategory = true
            categoryPulse &+= 1
            AccessibilityNotification.Announcement("先选分类").post()
            return false
        case nil: break
        }
        if categoryOnly, let onPick {
            guard let selection = selectedCategory else { return false }
            onPick(selection)
            return true
        }
        if let store, let editingID, categoryOnly {
            guard let selection = selectedCategory else { return false }
            guard store.ledger.current.entries.contains(where: { $0.id == editingID && $0.deletedAt == nil }) else {
                failure = "这笔账单已删除。"
                return false
            }
            let result = store.update("改分类") { try CategoryModel.confirm(selection, entryIDs: [editingID], in: &$0) }
            didSave = result
            return result
        }
        if editingID == nil, let person = draft.lendTo {
            return saveLend(to: person)
        }
        let selection = selectedCategory ?? (draft.isRoute || editingID != nil ? nil : shownSuggestion)
        guard let input = input(category: selection) else {
            failure = draft.accountID == nil ? "先选择一个账户。" : "请核对金额。"
            return false
        }
        let now = now
        let userSelected = selectedCategory != nil
        if let store, let editingID {
            let result = store.update("编辑") { try EntrySaveMapper.edit(editingID, input: input, in: &$0, now: now) }
            didSave = result
            return result
        }
        do {
            let change = try EntrySaveMapper.makeChange(input, in: ledger, now: now)
            // Whether the bill is already in a checked balance decides whether a card moves at all, so it is asked first.
            let found = EntrySaveCheck.check(change, in: ledger, now: now)
            if !found.reconciledAccounts.isEmpty, heldInCheckedBalance == nil {
                saveQuestion = .reconciled(accounts: found.reconciledAccounts.map(\.name), checkedOn: found.reconciledAccounts.map(\.anchorDate).max() ?? now, now: now)
                return false
            }
            let held = heldInCheckedBalance == true ? found.reconciledAccounts.map(\.id) : []
            let check = held.isEmpty ? found : EntrySaveCheck.check(change, in: ledger, now: now, heldIn: Set(held))
            if let card = check.overpaidCard, !overpaymentConfirmed {
                saveQuestion = .overpayment(card: card.name, amount: check.overpayment)
                return false
            }
            func apply(_ ledger: inout Ledger) throws {
                _ = try change.apply(to: &ledger)
                EntrySaveCheck.markInReconciledBalance(change, accountIDs: held, in: &ledger)
                guard userSelected, let selection else { return }
                for case .addEntry(let added) in change.items {
                    guard ledger.entries.first(where: { $0.id == added.id })?.relatedEntryID == nil,
                          SubcategoryClassifier.valid(selection, in: ledger, nature: added.nature) else { continue }
                    try CategoryModel.confirm(selection, entryIDs: [added.id], in: &ledger)
                }
            }
            let saved: Bool
            if let store {
                saved = store.update("记一笔", apply)
                if saved {
                    if !isPrefilled { store.entry.retainedEntryDraft = nil }
                    store.entry.rememberLastEntry(type: draft.tab, accountID: draft.accountID)
                }
            } else {
                try apply(&fixtureLedger)
                saved = true
            }
            didSave = saved
            return saved
        } catch {
            failure = error.localizedDescription
            return false
        }
    }

    /// 记下's question answered: the next save goes ahead with it.
    func answer(_ question: EntrySaveQuestion, heldInBalance: Bool? = nil) {
        switch question {
        case .overpayment: overpaymentConfirmed = true
        case .reconciled: heldInCheckedBalance = heldInBalance
        }
        saveQuestion = nil
    }

    /// 取消 on the question: nothing is saved and the next 记下 asks again.
    func dismissSaveQuestion() {
        saveQuestion = nil
        overpaymentConfirmed = false
        heldInCheckedBalance = nil
    }

    /// Canvas Q-Lend: a lend moves money to the person's 借出待收, never a spending category.
    private func saveLend(to person: String) -> Bool {
        guard let accountID = draft.accountID else {
            failure = "先选择一个账户。"
            return false
        }
        let amount = money, date = draft.date, now = now
        func apply(_ ledger: inout Ledger) throws {
            try LendingOperations.lend(amount, from: accountID, to: person, in: &ledger, date: date, now: now)
        }
        let saved: Bool
        if let store {
            saved = store.update("借出", apply)
            if saved {
                if !isPrefilled { store.entry.retainedEntryDraft = nil }
                store.entry.rememberLastEntry(type: draft.tab, accountID: accountID)
            }
        } else {
            do { try apply(&fixtureLedger); saved = true }
            catch { failure = error.localizedDescription; return false }
        }
        didSave = saved
        return saved
    }

    #if DEBUG
    func restoreFixtureDraft(_ previous: EntrySheetViewModel) {
        fixtureLedger = previous.fixtureLedger
        if previous.didSave || !previous.draft.hasContent {
            var fresh = EntrySheetDraft()
            fresh.type = previous.draft.type
            fresh.accountID = previous.draft.accountID
            fresh.date = now
            draft = fresh
        } else {
            draft = previous.draft
        }
        drawer = nil
        categoryPanel = false
        managingCategories = false
        needsCategory = false
        normalizeAccounts()
    }
    #endif

    func retainDraft() {
        guard let store, editingID == nil, !didSave, !isPrefilled || draft.hasContent else { return }
        store.entry.retainedEntryDraft = draft.hasContent ? RetainedDraft(draft) : nil
    }
}

/// YHU-34: 记下 stops once to ask what only the person knows.
enum EntrySaveQuestion: Equatable {
    /// A repayment would leave the card in credit by `amount`.
    case overpayment(card: String, amount: Int64)
    /// These accounts were checked on the bill's day; the bill may already be in that balance.
    case reconciled(accounts: [String], checkedToday: Bool)

    static func reconciled(accounts: [String], checkedOn: Date, now: Date) -> EntrySaveQuestion {
        .reconciled(accounts: accounts, checkedToday: Dates.day(checkedOn) == Dates.day(now))
    }

    var title: String {
        switch self {
        case .overpayment(_, let amount): "还完会多出 " + Money.text(amount)
        case .reconciled: "这笔已算在核对的余额里吗？"
        }
    }

    var message: String {
        switch self {
        case .overpayment(let card, _): "「\(card)」会变成溢缴款。"
        case .reconciled(let accounts, let today): "「" + accounts.joined(separator: "」「") + "」" + (today ? "今天" : "那天") + "核对过余额。"
        }
    }
}

/// 借出 shown before it is saved: 还能花 now and once the money has gone to the person.
struct EntryLendEffect: Equatable, Sendable {
    let before: Int64
    let after: Int64

    init?(lending amount: Int64, from accountID: UUID, to person: String, on date: Date, in ledger: Ledger, now: Date) {
        guard amount > 0 else { return nil }
        var lent = ledger
        guard (try? LendingOperations.lend(amount, from: accountID, to: person, in: &lent, date: date, now: now)) != nil else { return nil }
        before = Finance.spendableBreakdown(ledger, now: now).available
        after = Finance.spendableBreakdown(lent, now: now).available
        // Already overspent: 还能花 stays 0 either way, so there is nothing to show.
        if before == 0 && after == 0 { return nil }
    }

    /// Canvas Q-Lend: 还能花 a → b, the canvas's numbers only.
    var text: String {
        "还能花 " + Money.text(before, currency: false) + " → " + Money.text(after, currency: false)
    }
}
