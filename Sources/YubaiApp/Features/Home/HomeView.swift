import SwiftUI
import YubaiCore
import YubaiDesignSystem

enum HomeDisplay {
    static func signed(_ cents: Int64) -> String {
        (cents < 0 ? "−" : cents > 0 ? "+" : "") + Money.text(abs(cents), currency: false)
    }

    static func billAmount(_ entry: Entry) -> String {
        let sign = entry.nature.paired || entry.intoFixedSavings ? "" : entry.nature.inflow ? "+" : "−"
        return sign + Money.text(entry.amount, currency: false)
    }

    static func dsBudget(_ row: HomeBudget) -> DSBudget {
        DSBudget(id: row.id.uuidString, name: row.name, total: Money.text(row.amount, currency: false),
                 remaining: Money.text(row.over > 0 ? row.over : row.remaining, currency: false),
                 usedFraction: row.fraction, overspent: row.over > 0)
    }

    static func daysLeft(_ period: SpendableBreakdown) -> Int {
        if HomeFixture.current != nil, Dates.day(period.asOf) != Dates.day(period.cycleStart) {
            return max(1, period.daysLeft - 1)
        }
        return period.daysLeft
    }

    static func bars(_ daily: DailySpending, fixture: Bool) -> (days: [DSHero.Day], guide: CGFloat?) {
        let ceiling = fixture ? HomeSpec.fixtureBarMaximum : max(1, daily.amounts.max() ?? 0)
        func height(_ amount: Int64) -> CGFloat {
            min(DS.Size.dayBarsH, max(HomeSpec.barFloor, (CGFloat(amount) / CGFloat(ceiling) * DS.Size.dayBarsH).rounded()))
        }
        let days = daily.amounts.enumerated().map { index, amount in
            DSHero.Day(id: index, height: height(amount), state: index > daily.today ? .future
                : index == daily.today ? .today
                : amount > (fixture ? HomeSpec.fixtureBarWarning : daily.evenPace ?? .max) ? .warning : .past)
        }
        return (days, daily.evenPace.map { fixture ? HomeSpec.barGuide : height($0) })
    }

    /// A bill's icon: savings, transfers and income by what they are; spending by its category,
    /// the same icon the category shows everywhere else in the ledger.
    static func icon(_ entry: Entry, category: YubaiCore.Category?, name: String) -> DS.Icon {
        if entry.intoFixedSavings { return .saveFirst }
        if entry.nature.paired { return .transfer }
        if entry.nature == .income {
            if let category, category.icon != nil { return category.entryIcon }
            return .acctWallet
        }
        if let category { return category.entryIcon }
        if entry.planID != nil { return .subscription }
        return DS.Icon(category: name, symbol: "", income: false)
    }

    static func icon(_ account: Account) -> DS.Icon {
        switch account.kind {
        case .bank: .acctDebit
        case .cash: .acctCash
        case .credit: .acctCredit
        case .investment: .acctInvest
        case .receivable: .acctBalance
        }
    }
}

struct HomeView: View {
    let request: LedgerPreset?
    @Environment(AppStore.self) private var store

    var body: some View {
        let topupOffer = store.ledger.homeTasks.compactMap { task -> SavingsTopupOffer? in
            if case .savingsTopup(let offer) = task { return offer }
            return nil
        }.first
        let leftoverCycle = store.ledger.homeTasks.compactMap { task -> CycleSaving? in
            if case .cycleLeftover(let cycle) = task { return cycle }
            return nil
        }.first
        HomePage(ledger: store.ledger.current, now: store.ledger.financialNow, request: request, fixture: HomeFixture.current, scrollRequest: store.navigation.rootScrollRequest[.ledger, default: 0],
                 openBudget: { store.navigation.tabRouteRequest = .formula },
                 openSettings: { store.navigation.tabRouteRequest = .settings },
                 openImport: { store.navigation.sheet = .imports },
                 openBill: { store.openBill($0) },
                 openAsk: { store.openAsk($0, send: true) },
                 openMenu: { store.navigation.billMenu = $0 },
                 deleteBill: { store.deleteBill($0) },
                 menuAction: { store.perform($1, on: $0) },
                 recordSalary: { store.requestCapture(.prefilledEntry(.init(category: nil, amount: nil, purpose: "工资", nature: .income))) },
                 openRecurring: { store.navigation.tabRouteRequest = .recurring },
                 topupOffer: topupOffer,
                 resolveTopup: { offer, choice in
                     let label = choice == .makeUpNextCycle ? "本期补齐" : "上期认亏"
                     let toast = choice == .makeUpNextCycle
                         ? "已挂入本期补齐 " + Money.text(offer.amount, currency: false)
                         : "上期已认亏"
                     _ = store.update(label, entryMotion: false, toast: toast) {
                         try Reserve.resolveTopup(offer, choice: choice, in: &$0, now: store.ledger.financialNow)
                     }
                 },
                 leftoverCycle: leftoverCycle,
                 resolveLeftover: { cycle, choice, amount in
                     let label = choice == .save ? "并进存着" : "留着花"
                     let toast = choice == .save
                         ? "已并进存着 " + Money.text(amount, currency: false)
                         : "已留着花"
                     _ = store.update(label, entryMotion: false, toast: toast) {
                         try Savings.resolveLeftover(cycleStart: cycle.cycleStart, choice: choice,
                                                     amount: choice == .save ? amount : nil,
                                                     in: &$0, now: store.ledger.financialNow)
                     }
                 },
                 spendablePeriod: { store.ledger.funds.spendable },
                 budgetsValue: { store.ledger.homeBudgets },
                 dailySpendingValue: { store.ledger.homeDailySpending },
                 awaitingRecoveryIDs: { store.ledger.billsAwaitingRecovery },
                 pendingFixedValue: { store.ledger.pendingFixedOccurrences },
                 billGroups: { store.ledger.homeBillList(filter: $0, fixture: $1) },
                 entriesLookup: { store.ledger.entriesByID },
                 categoriesLookup: { store.ledger.categoriesByKey },
                 selection: store.selection,
                 openDay: { store.openEntry(on: $0) },
                 beginSelection: { store.beginBillSelection(with: $0) })
        .modifier(HomeMenuScrollLock())
        .overlay(alignment: .bottom) { HomeRunningOverlay() }
    }
}

private struct HomePage: View {
    let ledger: Ledger
    let now: Date
    let request: LedgerPreset?
    let fixture: HomeFixture?
    let scrollRequest: Int
    let openBudget: () -> Void
    let openSettings: () -> Void
    let openImport: () -> Void
    let openBill: (UUID) -> Void
    let openAsk: (String) -> Void
    let openMenu: (BillMenuRequest) -> Void
    let deleteBill: (Entry) -> Void
    let menuAction: (Entry, BillMenuAction) -> Void
    let recordSalary: () -> Void
    var openRecurring: () -> Void = {}
    var topupOffer: SavingsTopupOffer? = nil
    var resolveTopup: ((SavingsTopupOffer, SavingsTopupChoice) -> Void)? = nil
    var leftoverCycle: CycleSaving? = nil
    var resolveLeftover: ((CycleSaving, LeftoverChoice, Int64) -> Void)? = nil
    var spendablePeriod: (() -> SpendableBreakdown)? = nil
    var budgetsValue: (() -> HomeBudgets)? = nil
    var dailySpendingValue: (() -> DailySpending)? = nil
    var awaitingRecoveryIDs: (() -> Set<UUID>)? = nil
    var pendingFixedValue: (() -> [FixedFlowOccurrence])? = nil
    var billGroups: ((HomeBillFilter?, HomeFixture?) -> HomeBillList)? = nil
    var entriesLookup: (() -> [UUID: Entry])? = nil
    var categoriesLookup: (() -> [LedgerState.CategoryLookupKey: YubaiCore.Category])? = nil
    var selection: BillSelectionState? = nil
    var openDay: ((Date) -> Void)? = nil
    var beginSelection: ((UUID) -> Void)? = nil
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.yubaiRootNavigationHeight) private var navigationHeight
    @Environment(\.yubaiToastClearance) private var toastClearance
    @Environment(\.displayScale) private var displayScale
    @State private var searching = HomeFixture.current?.isSearch == true
    @State private var query = HomeFixture.current?.isSearch == true ? "打车" : ""
    @State private var preset: LedgerPreset?
    @State private var frames = BillRowFrames()
    @State private var selectionDrag = HomeSelectionDrag()
    @FocusState private var focused: Bool

    var body: some View {
        let _ = HomeRenderCounts.increment("homeBody")
        VStack(spacing: .zero) {
            // Reduce Motion: the search bar and the top bar swap with a fade only.
            Group {
                if searching { searchBar.padding(.horizontal, DS.Space.s20) }
                else if selecting, let selection { HomeSelectionTopBar(selection: selection) }
                else { HomeTopBar(openSettings: openSettings) }
            }.transition(.opacity.animation(DSMotion.animation(.layout, reduceMotion: reduceMotion, property: .opacity)))
            ScrollViewReader { scroll in
                // A List, so rows get the system swipe (iOS 26 only offers it here).
                List {
                    Group {
                        if searching {
                            searchResults
                        } else {
                            if preset == nil { hero.id("homeTop") }
                            if preset == nil && !selecting, let offer = topupOffer, let resolveTopup {
                                HomeShortfallCard(offer: offer,
                                                  mergedAmount: mergedAmount(for: offer),
                                                  truncatedAmount: truncatedAmount(for: offer)) { choice in
                                    resolveTopup(offer, choice)
                                }
                                .padding(.top, DS.Space.s12)
                                .transition(.opacity.animation(DSMotion.animation(.rowEnter, reduceMotion: reduceMotion, property: .opacity)))
                            } else if preset == nil && !selecting,
                                      let cycle = leftoverCycle,
                                      let resolveLeftover,
                                      let unspent = cycle.unspent, unspent > 0 {
                                let available = period.available
                                let savable = min(unspent, available)
                                // YHU-8 5A: cap leftover transfer to current available; hide when nothing can be saved.
                                if savable > 0 {
                                    HomeLeftoverCard(unspent: unspent, available: available, savable: savable) { choice in
                                        resolveLeftover(cycle, choice, savable)
                                    }
                                    .padding(.top, DS.Space.s12)
                                    .transition(.opacity.animation(DSMotion.animation(.rowEnter, reduceMotion: reduceMotion, property: .opacity)))
                                }
                            }
                            if !selecting {
                                // Its bottom gap becomes part of the first day line's tap area when that line opens 记一笔.
                                DSAskBar(onAsk: beginSearch).padding(.top, DS.Space.s16)
                                    .padding(.bottom, firstDayTappable ? .zero : DS.Space.s8)
                                    .transition(.opacity.animation(DSMotion.animation(.layout, reduceMotion: reduceMotion, property: .opacity)))
                            }
                            billDays
                        }
                    }
                    .listRowInsets(EdgeInsets(top: .zero, leading: DS.Space.s20, bottom: .zero, trailing: DS.Space.s20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(DS.Color.bg)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, .zero)
                .contentMargins(.bottom, (searching && focused ? .zero : navigationHeight) + DS.Space.s12 + toastClearance, for: .scrollContent)
                .scrollDismissesKeyboard(.interactively)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { selectionDrag.listFrame = $0 }
                .onChange(of: navigationHeight, initial: true) { _, height in selectionDrag.bottomInset = height }
                .task(id: selectionDrag.edge) { await autoScroll(scroll) }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("entriesScroll")
                .onChange(of: scrollRequest) {
                    cancelSearch()
                    Task { @MainActor in
                        await Task.yield()
                        withAnimation(DSMotion.animation(.scroll, reduceMotion: reduceMotion)) { scroll.scrollTo("homeTop", anchor: .top) }
                    }
                }
            }
        }.background(DS.Color.bg.ignoresSafeArea())
            .task {
                if fixture?.isSearch == true { focused = true }
            }
            .onChange(of: request, initial: true) { _, request in
                guard let request else { return }
                // Every preset is a filtered list, so it always comes with the search bar and its 取消;
                // without it the hero stayed hidden with no way back (only a second tap on 首页).
                preset = request
                query = request.search
                searching = true
            }
    }

    private var period: SpendableBreakdown { spendablePeriod?() ?? Finance.spendableBreakdown(ledger, now: now) }
    private var hero: some View {
        let period = period
        let chartLedger = fixture?.chartLedger(from: ledger) ?? ledger
        let series = if fixture != nil {
            DailySpending(in: chartLedger, period: period)
        } else {
            dailySpendingValue?() ?? DailySpending(in: chartLedger, period: period)
        }
        let bars = HomeDisplay.bars(series, fixture: fixture != nil)
        let over = period.showsSpendableDeficit
        // 超支 / 这个月花了 (no opening balance) / 还能花: the title and its amount come as one pair.
        let amount = period.headlineAmount
        let days = HomeDisplay.daysLeft(period)
        let daily = HomePace.daily(available: period.available, daysLeft: days)
        // Everyday spending only: fixed flows and rent were already reserved in 还要付 (YHU-37).
        let burn = HomePace.burn(spent: period.paceSpent, daysTotal: period.daysTotal, daysLeft: days)
        let projected: Int
        if fixture?.isTight == true, let today = series.amounts.last(where: { $0 > 0 }) {
            projected = HomePace.daysUntilSpent(available: period.available, perDay: today)
        } else {
            projected = HomePace.daysUntilSpent(available: period.available, perDay: burn)
        }
        let tight = fixture?.isTight == true
            || (fixture == nil && HomePace.isTight(available: period.available, fast: period.waterBar?.fast == true, daysUntilSpent: projected, daysLeft: days))
        let tint = over || tight ? DS.Color.warnInk : !period.offersFormula ? DS.Color.ink3 : DS.Color.ink
        let budgets = (budgetsValue?() ?? HomeBudgets(in: ledger, now: now)).home.map { HomeDisplay.dsBudget($0) }
        return VStack(spacing: .zero) {
            DSHero(amount: Money.text(amount, currency: true),
                   // Spec-Issues 7: overspent shows 每天 0.00, not an empty slot.
                   daily: over ? Money.text(0, currency: false) : period.offersFormula ? Money.text(daily, currency: false) : "",
                   remainingDays: days, days: bars.days, budgets: [], onAmount: openBudget,
                   title: period.headlineTitle, tint: tint, titleTint: over || tight ? DS.Color.warnInk : DS.Color.ink3,
                   guide: bars.guide)
            let salaryDue = HomeSalaryStatus.make(ledger, now: now).isDue
            if salaryDue {
                HomeStatus(text: "工资未到账", action: "记工资", onAction: recordSalary, identifier: "recordSalary")
            } else if !over && tight {
                let date = Dates.addDays(projected, to: now)
                HomeStatus(text: "照这个速度，\(BudgetPageDate.text(date)) 花完")
            }
            if fixture == nil {
                let anchorID = salaryDue ? Finance.anchorPlan(in: ledger, now: now)?.id : nil
                let pending = (pendingFixedValue?() ?? SettingsSummary.pendingFixedOccurrences(in: ledger, now: now))
                    .filter { anchorID == nil || $0.planID != anchorID }
                if !pending.isEmpty {
                    let label = pending.count == 1 ? "\(pending[0].title) 待确认" : "\(pending.count) 笔固定收支待确认"
                    HomeStatus(text: label, action: "去确认", onAction: openRecurring, identifier: "homePendingFixedFlows")
                }
            }
            DSHomeBudgetColumns(budgets: budgets, onBudget: openBudget)
        }
    }

    private func mergedAmount(for offer: SavingsTopupOffer) -> Int64 {
        offer.withdrawals.reduce(Int64(0)) { total, item in
            guard case .cycleShortfall(let start) = item,
                  let cycle = ledger.savingHistory.first(where: { $0.cycleStart == start }) else { return total }
            return total + cycle.saved
        }
    }

    private func truncatedAmount(for offer: SavingsTopupOffer) -> Int64 {
        offer.withdrawals.reduce(Int64(0)) { total, item in
            guard case .cycleShortfall(let start) = item,
                  let cycle = ledger.savingHistory.first(where: { $0.cycleStart == start }) else { return total }
            return total + (cycle.reserveTruncated ?? 0)
        }
    }

    /// Bills grouped by day: one `Section` a day, the day line as its header, every row a single view.
    /// The grouping is cached in `LedgerState` across body passes and tab switches.
    @ViewBuilder private var billDays: some View {
        let accounts = accountsByID
        let accountNames = accounts.mapValues(\.name)
        let entriesByID = resolvedEntriesByID
        let categoriesByKey = resolvedCategoriesByKey
        let recoveryIDs = pendingIDs
        let groups = billGroups?(preset?.billFilter, fixture)
            ?? HomeBillList(ledger: ledger, now: now, filter: preset?.billFilter, include: { fixture?.shows($0) ?? true })
        let _ = selectionDrag.prepare(order: groups.days.flatMap { $0.entries.map(\.id) }, frames: frames, selection: selection)
        if preset != nil {
            DSDayHeader(title: "\(groups.count.formatted()) 笔", total: HomeDisplay.signed(groups.net))
                .accessibilityIdentifier("entriesSearchTotal")
                .homeRow()
        }
        if preset == nil && ledger.activeEntries.isEmpty {
            // An empty ledger: the count and one way in. Gone with the first entry.
            DSDayHeader(title: "0 笔", total: "").accessibilityAddTraits(.isHeader).homeRow()
            DSButton("导入账单", kind: .secondary, action: openImport)
                .accessibilityIdentifier("homeImportBills")
                .padding(.top, DS.Space.s8)
                .homeRow()
        }
        ForEach(groups.days) { day in
            Section {
                // The day line is the section's first row, not its header, so it scrolls away like the canvas.
                let title = HomeBillList.dayTitle(day.day, now: now)
                let total = day.net == 0 || fixture == .home(.empty) ? "" : HomeDisplay.signed(day.net)
                let header = DSDayHeader(title: title, total: total, today: day.day == Dates.day(now), first: day.day == groups.days.first?.day)
                if preset == nil && !selecting, let openDay {
                    // Canvas Q-Day: the whole line is a shortcut to 记一笔 on that day.
                    HomeDayHeaderButton(header: header, label: total.isEmpty ? title : title + "，合计 " + total,
                                        first: day.day == groups.days.first?.day) {
                        focused = false
                        openDay(day.day)
                    }
                    .accessibilityIdentifier("homeDay_" + Dates.monthDay(day.day))
                    .homeRow(inset: .zero)
                } else {
                    header.accessibilityAddTraits(.isHeader).homeRow()
                }
                ForEach(Array(day.entries.enumerated()), id: \.element.id) { index, entry in
                    billRow(entry, account: accounts[entry.accountID], pending: recoveryIDs.contains(entry.id), separator: index > 0, accountNames: accountNames,
                            entriesByID: entriesByID, categoriesByKey: categoriesByKey)
                        .dsRowEnter(index: min(day.offset + index, DailySpending.columnCount))
                        .homeRow(selection: selection ?? .inert, id: entry.id)
                }
            }
        }
    }

    private var pendingIDs: Set<UUID> { awaitingRecoveryIDs?() ?? ledger.billsAwaitingRecovery(now: now) }

    private var accountsByID: [UUID: Account] {
        Dictionary(uniqueKeysWithValues: ledger.accounts.map { ($0.id, $0) })
    }

    private var resolvedEntriesByID: [UUID: Entry] {
        entriesLookup?() ?? Dictionary(uniqueKeysWithValues: ledger.entries.map { ($0.id, $0) })
    }

    private var resolvedCategoriesByKey: [LedgerState.CategoryLookupKey: YubaiCore.Category] {
        categoriesLookup?() ?? Dictionary(ledger.categories.map {
            (LedgerState.CategoryLookupKey(name: $0.name, income: $0.income), $0)
        }, uniquingKeysWith: { first, _ in first })
    }

    private func billRow(_ entry: Entry, account: Account?, pending: Bool, separator: Bool, accountNames: [UUID: String],
                         entriesByID: [UUID: Entry],
                         categoriesByKey: [LedgerState.CategoryLookupKey: YubaiCore.Category]) -> some View {
        let assignment = ledger.normalizedCategory(for: entry, entriesByID: entriesByID)
        let category = assignment.category
        let name = entry.specificName(assignment, accountNames: accountNames)
        let tag: DSInlineTag? = pending ? .init(title: entry.pendingRecovery == .split ? "待 AA" : "待报销")
            : entry.intoFixedSavings ? .init(title: "存入", tone: .positive)
            : entry.fromReserve ? .init(title: "从存着出", tone: .quiet) : nil
        // The name is the most specific thing entered; a bill with its own words keeps its subcategory on the second line.
        let subcategory = entry.subcategoryBesideName(assignment)
        // A card's name is written unless the name already says it (招行 → 信用卡).
        let cardName = account.flatMap { $0.kind == .credit && !name.contains($0.name) ? $0.name : nil }
        let details = searching ? [Dates.monthDay(entry.date), subcategory, account?.name].compactMap { $0 }
            : [subcategory, cardName].compactMap { $0 }
        let secondLine = details.isEmpty ? nil : details.joined(separator: " · ")
        let icon = HomeDisplay.icon(entry, category: categoriesByKey[.init(name: category, income: entry.nature.categoryIncome)],
                                    name: category)
        let amount = HomeDisplay.billAmount(entry)
        let amountColor = entry.nature.inflow || entry.intoFixedSavings ? DS.Color.accentInk : DS.Color.ink
        let frames = frames
        let selecting = selecting
        let selection = selection
        let drag = selectionDrag
        let beginSelection = beginSelection
        let allowsSelection = !searching
        let spoken = BillSpeech.label([name, subcategory ?? category, account?.name,
                                       BillSpeech.amount(entry.amount, BillSpeech.direction(of: entry)),
                                       tag?.title, HomeBillList.dayTitle(Dates.day(entry.date), now: now)])
        return HomeBillButton(onTap: {
            focused = false
            if selecting, let selection { selection.toggle(entry.id) } else { openBill(entry.id) }
        }, onHold: {
            focused = false
            openMenu(BillMenuRequest(entryID: entry.id, frame: frames.frames[entry.id] ?? .zero, icon: icon,
                                     name: name, amount: amount, detail: secondLine,
                                     amountColor: amountColor, allowsSelection: allowsSelection))
        }, holds: !selecting) {
            HStack(spacing: .zero) {
                // Canvas Q-Select: the check pushes in from the left, the row moves right by its column.
                if selecting, let selection {
                    HomeSelectionCheck(id: entry.id, selection: selection)
                        .contentShape(Rectangle())
                        .gesture(drag.gesture)
                        // Reduce Motion: the check fades in place instead of pushing in.
                        .transition((reduceMotion ? AnyTransition.opacity : .move(edge: .leading).combined(with: .opacity))
                            .animation(DSMotion.animation(.layout, reduceMotion: reduceMotion, property: .opacity)))
                }
                DSListRow(icon: icon, name: name, amount: amount, detail: secondLine, tag: tag, separator: separator,
                          amountColor: amountColor)
            }
            .contentShape(Rectangle())
        }
            .accessibilityLabel(spoken)
            .modifier(HomeSelectionTraits(id: entry.id, selection: selection ?? .inert))
            .accessibilityIdentifier("ledgerEntry_" + entry.id.uuidString)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.frames[entry.id] = $0 }
            .nativeSwipeActions(edge: .trailing, allowsFullSwipe: true) {
                if !selecting {
                    Button(role: .destructive) { deleteBill(entry) } label: {
                        Label { Text("删除") } icon: { DS.Icon.delete.templateImage(size: HomeSpec.swipeIcon, scale: displayScale) }
                    }.tint(DS.Color.warnStrong)
                }
            }
            // 改分类 only where the menu offers it; deleting stays the system swipe's own action.
            .accessibilityActions {
                if !selecting {
                    Button("编辑") { menuAction(entry, .edit) }
                    Button("再记一笔") { menuAction(entry, .duplicate) }
                    if entry.canRecategorize { Button("改分类") { menuAction(entry, .recategorize) } }
                    if allowsSelection, let beginSelection {
                        Button("多选") {
                            withAnimation(DSMotion.animation(.layout, reduceMotion: reduceMotion)) { beginSelection(entry.id) }
                        }
                    }
                }
            }
    }

    private var selecting: Bool { selection?.active == true && !searching }
    /// The first day line opens 记一笔 and sits right under 问余白.
    private var firstDayTappable: Bool { preset == nil && !selecting && openDay != nil && ledger.entries.contains { $0.deletedAt == nil } }

    /// Canvas Q-Spec 手势: dragging the check column to the list's top or bottom edge scrolls on, one row at a time.
    private func autoScroll(_ scroll: ScrollViewProxy) async {
        while !Task.isCancelled, let target = selectionDrag.nextScrollTarget() {
            withAnimation(DSMotion.animation(.scroll, reduceMotion: reduceMotion)) {
                scroll.scrollTo(target, anchor: selectionDrag.edge > 0 ? .bottom : .top)
            }
            do { try await Task.sleep(for: .seconds(HomeSpec.selectionScrollStep)) } catch { return }
            selectionDrag.reapply()
        }
    }

    private var searchBar: some View {
        HStack(spacing: DS.Space.s12) {
            HStack(spacing: DS.Space.s8) {
                DSIconView(icon: .search, size: DS.Size.brandTile, color: DS.Color.ink3)
                DSHomeSearchField(text: $query, focus: $focused, onSubmit: { focused = false })
            }.padding(.horizontal, HomeSpec.askInset)
                .frame(minHeight: HomeSpec.statusHeight).dsPill(DS.Color.raised)
                .overlay(DS.Shape.pill.strokeBorder(DS.Color.accent, lineWidth: HomeSpec.searchBorder))
            Button(action: cancelSearch) {
                Text("取消").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.accentInk).fixedSize()
            }.dsPressStyle().accessibilityIdentifier("entriesSearchCancel")
        }
    }

    @ViewBuilder private var searchResults: some View {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if needle.isEmpty, preset != nil {
            billDays
        } else if !needle.isEmpty {
            let results = ledger.searchBills(needle, now: now, scope: preset?.billFilter)
            let accounts = accountsByID
        let accountNames = accounts.mapValues(\.name)
            let entriesByID = resolvedEntriesByID
            let categoriesByKey = resolvedCategoriesByKey
            let pending = pendingIDs
            Button {
                focused = false
                openAsk(needle)
            } label: {
                HStack(spacing: DS.Space.s12) {
                    DSIconView(icon: .chat, size: DS.Size.brandTile, color: DS.Color.accentInk)
                        .frame(width: HomeSpec.tile32, height: HomeSpec.tile32).dsSurface(DS.Color.accentSoft, radius: DS.Radius.s)
                    Text("问余白「\(needle)」").dsText(HomeSpec.medium).lineLimit(1)
                    Spacer(minLength: .zero)
                    DSIconView(icon: .chevron, size: DS.Space.s16, color: DS.Color.ink3)
                }.foregroundStyle(DS.Color.accentInk).frame(height: SettingsSpec.row).contentShape(Rectangle())
            }.dsPressStyle().padding(.top, DS.Space.s4).accessibilityIdentifier("askHomeSearch")
            DS.Color.separator.frame(height: DS.Stroke.hairline)
            DSDayHeader(title: "\(results.count.formatted()) 笔", total: HomeDisplay.signed(HomeBillList.net(results)))
                .accessibilityIdentifier("entriesSearchTotal")
            ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                billRow(entry, account: accounts[entry.accountID], pending: pending.contains(entry.id), separator: index > 0,
                        accountNames: accountNames, entriesByID: entriesByID, categoriesByKey: categoriesByKey)
            }
        }
    }

    private func beginSearch() {
        withAnimation(DSMotion.animation(.layout, reduceMotion: reduceMotion)) { searching = true }
        Task { @MainActor in
            await Task.yield()
            if searching { focused = true }
        }
    }

    private func cancelSearch() {
        focused = false
        withAnimation(DSMotion.animation(.layout, reduceMotion: reduceMotion)) {
            searching = false
            query = ""
            preset = nil
        }
    }
}

private extension View {
    /// A home List row: 20 in from each edge, no system separator, page background.
    func homeRow(inset: CGFloat = DS.Space.s20) -> some View {
        listRowInsets(EdgeInsets(top: .zero, leading: inset, bottom: .zero, trailing: inset))
            .listRowSeparator(.hidden)
            .listRowBackground(DS.Color.bg)
    }

    /// A bill row. Its ground always follows the picks (bg when not picking), so picking never rebuilds the row.
    func homeRow(selection: BillSelectionState, id: UUID) -> some View {
        listRowInsets(EdgeInsets(top: .zero, leading: DS.Space.s20, bottom: .zero, trailing: DS.Space.s20))
            .listRowSeparator(.hidden)
            .listRowBackground(HomeSelectionRowBackground(id: id, selection: selection))
    }
}

/// While the long-press menu is up the finger that opened it must not scroll the list.
/// Read here, not in `HomeView.body`, so opening the menu does not rebuild the page.
private struct HomeMenuScrollLock: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.scrollDisabled(store.navigation.billMenu != nil)
    }
}

struct HomeTopBar: View {
    let openSettings: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: .zero)
            Button(action: openSettings) {
                DSIconView(icon: .settings, size: HomeSpec.navIcon, color: DS.Color.ink)
                    .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
            }.dsPressStyle().accessibilityLabel("设置").accessibilityIdentifier("openSettings")
        }.padding(.horizontal, DS.Space.s20)
            .accessibilityElement(children: .contain).accessibilityIdentifier("rootHeaderRegion")
    }
}

private struct HomeStatus: View {
    let text: String
    var action: String?
    var onAction: () -> Void = {}
    var identifier = ""

    var body: some View {
        HStack(spacing: DS.Space.s8) {
            Text(text).dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.warnInk).dsFillWidth()
            if let action {
                Button(action: onAction) {
                    Text(action).dsText(HomeSpec.smallStrong).monospacedDigit().foregroundStyle(DS.Color.ink)
                        .padding(.horizontal, DS.Space.s12).frame(height: HomeSpec.statusButton)
                        .dsSurface(DS.Color.raised, radius: DS.Radius.s)
                        .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.buttonStyle(EntryTactileButtonStyle()).accessibilityIdentifier(identifier)
            }
        }.padding(.leading, DS.Space.s12).padding(.trailing, HomeSpec.gap6)
            .frame(height: HomeSpec.statusHeight).dsSurface(DS.Color.warnSoft, radius: DS.Radius.s)
            .frame(minHeight: action == nil ? nil : DS.Size.tapMin)
            .padding(.top, DS.Space.s12)
    }
}

/// canvas yhu-8/yhu8-Specs.dc.html: 做法 B payday shortfall / reserve top-up confirmation card.
private struct HomeShortfallCard: View {
    let offer: SavingsTopupOffer
    let mergedAmount: Int64
    let truncatedAmount: Int64
    let resolve: (SavingsTopupChoice) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicType

    private var title: String {
        if offer.shortfallAmount > 0 && offer.withdrawalAmount == 0 {
            return "上期少存 " + Money.text(offer.amount, currency: false)
        }
        return "待补存着 " + Money.text(offer.amount, currency: false)
    }

    /// Payday view (YHU-33): when both a gap and a 存着 withdrawal are owed, name each amount.
    private var subFact: String? {
        var parts: [String] = []
        if offer.shortfallAmount > 0 && offer.withdrawalAmount > 0 {
            parts.append("上期少存 " + Money.text(offer.shortfallAmount, currency: false))
            parts.append("动用存着 " + Money.text(offer.withdrawalAmount, currency: false))
        }
        if truncatedAmount > 0 {
            parts.append("含冲抵存着 " + Money.text(truncatedAmount, currency: false))
        } else if parts.isEmpty && offer.shortfallAmount > 0 && mergedAmount > 0 {
            parts.append("已并入 " + Money.text(mergedAmount, currency: false))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        let stacked = dynamicType.isAccessibilitySize
        VStack(alignment: .leading, spacing: DS.Space.s12) {
            VStack(alignment: .leading, spacing: DS.Space.s4) {
                HStack(spacing: DS.Space.s8) {
                    Text(title).dsText(DS.Font.tTitle).monospacedDigit()
                        .foregroundStyle(DS.Color.warnStrong).lineLimit(1)
                        .minimumScaleFactor(HomeSpec.numberMinimumScale)
                    Spacer(minLength: .zero)
                    DSIconView(icon: .saveFirst, size: DS.Size.icon, color: DS.Color.warnInk)
                        .accessibilityHidden(true)
                }
                if let subFact {
                    Text(subFact)
                        .dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.warnInk)
                }
            }
            let layout = stacked
                ? AnyLayout(VStackLayout(spacing: DS.Space.s8))
                : AnyLayout(HStackLayout(spacing: DS.Space.s8))
            layout {
                actionButton("本期补齐", primary: true, identifier: "shortfallMakeUp") { resolve(.makeUpNextCycle) }
                actionButton("上期认亏", primary: false, identifier: "shortfallForgive") { resolve(.forgive) }
            }
        }
        .padding(DS.Space.s16)
        .dsFillWidth()
        .dsSurface(DS.Color.warnSoft, radius: DS.Radius.m)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("homeShortfallCard")
    }

    private func actionButton(_ label: String, primary: Bool, identifier: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).dsText(DS.Font.tPill).fontWeight(.semibold)
                .foregroundStyle(primary ? DS.Color.onBrand : DS.Color.warnStrong)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .frame(maxWidth: .infinity, minHeight: HomeSpec.statusHeight)
                .dsPill(primary ? DS.Color.warn : DS.Color.raised)
                .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
        }.dsPressStyle().accessibilityIdentifier(identifier)
    }
}

/// canvas yhu-8/yhu8-Specs.dc.html: payday leftover confirmation card (5A truncation when current available < unspent).
private struct HomeLeftoverCard: View {
    let unspent: Int64
    let available: Int64
    let savable: Int64
    let resolve: (LeftoverChoice) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicType

    private var capped: Bool { savable < unspent }
    private var primaryTitle: String {
        capped ? "存 " + Money.text(savable, currency: false) + " 进存着" : "并进存着"
    }

    var body: some View {
        let stacked = dynamicType.isAccessibilitySize
        VStack(alignment: .leading, spacing: DS.Space.s12) {
            VStack(alignment: .leading, spacing: DS.Space.s4) {
                HStack(spacing: DS.Space.s8) {
                    Text("上期多剩 " + Money.text(unspent, currency: false))
                        .dsText(DS.Font.tTitle).monospacedDigit()
                        .foregroundStyle(DS.Color.accentInk).lineLimit(1)
                        .minimumScaleFactor(HomeSpec.numberMinimumScale)
                    Spacer(minLength: .zero)
                    DSIconView(icon: .saveFirst, size: DS.Size.icon, color: DS.Color.accentInk)
                        .accessibilityHidden(true)
                }
                if capped {
                    Text("当前还能花 " + Money.text(available, currency: false))
                        .dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink2)
                }
            }
            let layout = stacked
                ? AnyLayout(VStackLayout(spacing: DS.Space.s8))
                : AnyLayout(HStackLayout(spacing: DS.Space.s8))
            layout {
                Button { resolve(.save) } label: {
                    Text(primaryTitle).dsText(DS.Font.tPill).fontWeight(.semibold).monospacedDigit()
                        .foregroundStyle(DS.Color.accentInk)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        .padding(.horizontal, DS.Space.s12)
                        .frame(maxWidth: .infinity, minHeight: HomeSpec.statusHeight)
                        .dsPill(DS.Color.selected)
                        .dsShadow(DS.Shadow.near)
                        .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.dsPressStyle().accessibilityIdentifier("leftoverSave")
                Button { resolve(.keep) } label: {
                    Text("留着花").dsText(DS.Font.tPill).fontWeight(.semibold)
                        .foregroundStyle(DS.Color.ink2)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        .padding(.horizontal, DS.Space.s12)
                        .frame(maxWidth: .infinity, minHeight: HomeSpec.statusHeight)
                        .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.dsPressStyle().accessibilityIdentifier("leftoverKeep")
            }
        }
        .padding(DS.Space.s16)
        .dsFillWidth()
        .dsSurface(DS.Color.accentSoft, radius: DS.Radius.m)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("homeLeftoverCard")
    }
}

/// 余白在算: a question still running after 问余白 was closed. Tap to reopen.
private struct HomeRunningOverlay: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if HomeFixture.current?.isRunning == true || (store.ask.busy && store.ask.request == nil) {
            Button { store.openAsk() } label: {
                HomeRunningPill(task: HomeFixture.current?.isRunning == true ? "核对购物预算…" : store.ask.runningLabel)
            }.dsPressStyle().padding(.bottom, HomeSpec.statusBottom)
                .accessibilityIdentifier("askRunning")
                .transition(.opacity)
        }
    }
}

struct HomeRunningPill: View {
    let task: String

    var body: some View {
        HStack(spacing: DS.Space.s8) {
            HomeRunningDots()
            Text(task).dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink).lineLimit(1).fixedSize()
            Text(DeepSeekProvider.displayName).dsText(HomeSpec.pillBadge)
                .foregroundStyle(DS.Color.accentInk).padding(.horizontal, DS.Space.s8)
                .frame(height: HomeSpec.pillBadgeHeight).dsPill(DS.Color.accentSoft)
        }.padding(.leading, HomeSpec.askInset).padding(.trailing, DS.Space.s8)
            .frame(height: HomeSpec.statusHeight)
            .background(DS.Color.raised, in: Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.hairline))
            .dsShadow(DS.Shadow.near)
            .accessibilityElement(children: .combine)
    }
}

/// Three dots at 1 / .6 / .3 that hand the bright one along; still under Reduce Motion.
private struct HomeRunningDots: View {
    @Environment(\.dsReduceMotion) private var dsReduceMotion
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled

    var body: some View {
        let still = !animationsEnabled || dsReduceMotion
        PhaseAnimator(still ? [0] : [0, 1, 2]) { phase in
            HStack(spacing: HomeSpec.statusDotGap) {
                ForEach(HomeSpec.statusDotOpacities.indices, id: \.self) { index in
                    let count = HomeSpec.statusDotOpacities.count
                    Circle().fill(DS.Color.accent).frame(width: HomeSpec.statusDots, height: HomeSpec.statusDots)
                        .opacity(HomeSpec.statusDotOpacities[(index - phase + count) % count])
                }
            }
        } animation: { _ in DSMotion.animation(.stateChange, reduceMotion: still) }
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("首页") {
    let fixture = HomeFixture.home(.normal)
    HomePage(ledger: fixture.makeLedger().ledger, now: fixture.now, request: nil, fixture: fixture, scrollRequest: 0,
             openBudget: {}, openSettings: {}, openImport: {}, openBill: { _ in }, openAsk: { _ in },
             openMenu: { _ in }, deleteBill: { _ in }, menuAction: { _, _ in },
             recordSalary: {})
        .safeAreaInset(edge: .bottom, spacing: .zero) { DSTabBar(selection: .constant(.home), onEntry: {}) }
}

#Preview("首页 · 空账本") {
    let fixture = HomeFixture.home(.noBills)
    HomePage(ledger: fixture.makeLedger().ledger, now: fixture.now, request: nil, fixture: fixture, scrollRequest: 0,
             openBudget: {}, openSettings: {}, openImport: {}, openBill: { _ in }, openAsk: { _ in },
             openMenu: { _ in }, deleteBill: { _ in }, menuAction: { _, _ in },
             recordSalary: {})
}
#endif
