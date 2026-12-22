import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UserNotifications
#endif

// MARK: 固定收支

struct RecurringView: View {
    @Environment(AppStore.self) private var store
    @State private var month: Date?
    @State private var selectedDay: Date?
    /// The stopped row whose 恢复 / 删除 choice is up, then the one whose 删除 is being confirmed (YHU-13).
    @State private var stoppedChoice: FixedFlowArrangement?
    @State private var deleting: FixedFlowArrangement?
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = SettingsRenderCounts.hit("recurringBody")
        let ledger = store.ledger.current, now = store.ledger.financialNow
        let total = SettingsSummary.monthlyFixed(in: ledger, now: now)
        let subscriptions = SettingsSummary.fixedPlans(in: ledger, now: now)
        let pending = store.ledger.pendingFixedOccurrences
        let pendingPlanIDs = Set(pending.compactMap(\.planID))
        let stopped = SettingsSummary.stoppedFixedPlans(in: ledger, now: now)
        let shown = month ?? store.settingsFixture?.calendarMonth ?? Dates.calendar.dateInterval(of: .month, for: now)!.start
        ZStack {
            VStack(spacing: .zero) {
                OverviewNavigationBar(title: "固定收支", add: { store.requestCapture(.fixedFlow(nil)) }, addLabel: "加固定收支")
                ScrollView {
                    VStack(alignment: .leading, spacing: .zero) {
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s8) {
                            Text(OverviewDisplay.money(total.total)).dsText(SettingsSpec.total).foregroundStyle(DS.Color.ink)
                                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).accessibilityIdentifier("recurringTotal")
                            Text("每月 · \(subscriptions.count.formatted()) 项").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                        }
                        .padding(.horizontal, DS.Space.s20).padding(.top, SettingsSpec.headerTop)
                        SubscriptionCalendar(month: shown, now: now, ledger: ledger, step: { offset in
                            withAnimation(DSMotion.animation(.layout, reduceMotion: reduceMotion)) { month = Dates.addMonths(offset, to: shown) }
                        }, selectDay: { date in
                            selectedDay = date
                        })
                        .padding(.horizontal, DS.Space.s16).padding(.top, SettingsSpec.cardTop)

                        if !pending.isEmpty {
                            pendingSection(pending, ledger: ledger, now: now)
                                .padding(.horizontal, DS.Space.s16).padding(.top, SettingsSpec.cardTop)
                                .transition(appear)
                        }

                        if !subscriptions.isEmpty {
                            VStack(spacing: .zero) {
                                ForEach(Array(subscriptions.enumerated()), id: \.element.plan.id) { index, item in
                                    subscriptionRow(item.plan, due: item.due, isPending: pendingPlanIDs.contains(item.plan.id), now: now, separator: index > 0)
                                        .transition(appear)
                                }
                            }
                            .padding(.horizontal, SettingsSpec.cardInset)
                            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
                            .padding(.horizontal, DS.Space.s16).padding(.top, SettingsSpec.cardTop)
                            // 加上 / a save that moves a plan: rows slide to their due order (smooth); with reduced motion
                            // they only fade. Scoped to the list: the total and the calendar change without motion.
                            .animation(DSMotion.animation(.layout, reduceMotion: reduceMotion), value: subscriptions.map(\.plan.id))
                            .transition(appear)
                        }

                        if !stopped.isEmpty {
                            stoppedSection(stopped, ledger: ledger)
                                .padding(.horizontal, DS.Space.s16).padding(.top, SettingsSpec.cardTop)
                                .transition(appear)
                        }
                    }
                    .padding(.bottom, DS.Space.s28)
                }.scrollIndicators(.hidden).accessibilityIdentifier("recurringScroll")
            }
            .background(DS.Color.bg.ignoresSafeArea())
            .accessibilityHidden(selectedDay != nil || stoppedChoice != nil || deleting != nil)

            if let day = selectedDay {
                RecurringDayDrawer(
                    day: day,
                    now: now,
                    ledger: ledger,
                    rows: SettingsSummary.dayOccurrences(on: day, in: ledger, now: now),
                    openPlan: { planID in
                        selectedDay = nil
                        store.requestCapture(.fixedFlow(planID))
                    },
                    close: { selectedDay = nil }
                )
                .id(day)
            }

            if let row = stoppedChoice {
                BottomChoiceSheet(title: row.title, choices: [
                    .init(title: "恢复", identifier: "stoppedFixedResume") { resume(row) },
                    .init(title: "删除", warn: true, identifier: "stoppedFixedDelete") { stoppedChoice = nil; deleting = row },
                ], identifier: "stoppedFixedSheet", cancel: { stoppedChoice = nil })
                .id(row.id)
            }
            if let row = deleting {
                BottomChoiceSheet(title: "删除「\(row.title)」？", consequence: deleteConsequence(row), choices: [
                    .init(title: "删除", warn: true, identifier: "stoppedFixedDeleteConfirm") { delete(row) },
                ], identifier: "stoppedFixedDeleteSheet", cancel: { deleting = nil })
                .id(row.id)
            }
        }
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// A new row and the list card fade in, also with reduced motion.
    private var appear: AnyTransition {
        .opacity.animation(DSMotion.animation(.layout, reduceMotion: reduceMotion, property: .opacity))
    }

    private func pendingSection(_ rows: [FixedFlowOccurrence], ledger: Ledger, now: Date) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            HStack(spacing: DS.Space.s8) {
                Text("待确认").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.warnInk)
                Text("\(rows.count.formatted()) 项").dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
            }
            .padding(.horizontal, DS.Space.s4)
            .accessibilityAddTraits(.isHeader)

            VStack(spacing: .zero) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    pendingRow(row, ledger: ledger, now: now, separator: index > 0)
                }
            }
            .padding(.horizontal, SettingsSpec.cardInset)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(DS.Color.warn, lineWidth: DS.Stroke.hairline)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recurringPendingSection")
    }

    private func pendingRow(_ row: FixedFlowOccurrence, ledger: Ledger, now: Date, separator: Bool) -> some View {
        let plan = row.planID.flatMap { id in ledger.plans.first { $0.id == id } }
        let days = row.overdueDays(now: now)
        let dateText = SettingsDisplay.monthDay(row.date)
        let status = days > 0 ? "\(dateText) · 过了 \(days) 天" : "\(dateText) · 今天"
        let amountText = (row.inflow ? "+" : "") + OverviewDisplay.money(row.amount)
        return VStack(spacing: DS.Space.s8) {
            Button {
                if let planID = row.planID { store.requestCapture(.fixedFlow(planID)) }
            } label: {
                HStack(spacing: DS.Space.s12) {
                    DSBrandTile(name: row.title, slug: plan?.iconSlug, size: SettingsSpec.rowTile, shape: row.inflow ? .circle : .square,
                                fallback: DSBrandCatalog.categoryIcon(planID: row.planID, inflow: row.inflow, in: ledger))
                    VStack(alignment: .leading, spacing: .zero) {
                        Text(row.title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1)
                        Text(status).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.warnInk).lineLimit(1)
                    }
                    Spacer(minLength: DS.Space.s8)
                    Text(amountText).dsText(DS.Font.nSpine)
                        .foregroundStyle(row.inflow ? DS.Color.accentInk : DS.Color.ink)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                }
                .contentShape(Rectangle())
            }
            .dsPressStyle()

            let buttons = Group {
                Button { skipPending(row) } label: {
                    Text("跳过").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink2)
                        .padding(.horizontal, SettingsSpec.pillInset)
                        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: SettingsSpec.pillHeight)
                        .background(DS.Color.surface, in: DS.Shape.pill)
                        .frame(minHeight: DS.Size.tapMin)
                        .contentShape(Rectangle())
                }
                .dsPressStyle()
                .accessibilityIdentifier("skipPending_" + row.title)

                Button { settlePending(row) } label: {
                    Text(row.inflow ? "已收到" : "记下").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.onAccent)
                        .padding(.horizontal, SettingsSpec.pillInset)
                        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: SettingsSpec.pillHeight)
                        .background(DS.Color.accent, in: DS.Shape.pill)
                        .frame(minHeight: DS.Size.tapMin)
                        .contentShape(Rectangle())
                }
                .dsPressStyle()
                .accessibilityIdentifier("confirmPending_" + row.title)
            }
            if typeSize.isAccessibilitySize {
                VStack(spacing: DS.Space.s8) { buttons }
            } else {
                HStack(spacing: DS.Space.s8) {
                    Spacer(minLength: .zero)
                    buttons
                }
            }
        }
        .padding(.vertical, DS.Space.s12)
        .overlay(alignment: .top) {
            if separator {
                DS.Color.separator.frame(height: DS.Stroke.hairline)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pendingFixed_" + row.title)
    }

    private func settlePending(_ row: FixedFlowOccurrence) {
        guard let planID = row.planID else { return }
        let now = store.ledger.financialNow
        let toast = (row.inflow ? "已收到「" : "已记下「") + row.title + "」"
        _ = store.update(row.inflow ? "收到固定收入" : "记下固定支出", entryMotion: false, toast: toast) { ledger in
            // A late payday goes through 记工资's confirmation, so its new period starts and the last one closes.
            try FixedFlows.settlePending(planID: planID, occurrence: row.date, in: &ledger, now: now)
        }
    }

    private func skipPending(_ row: FixedFlowOccurrence) {
        guard let planID = row.planID else { return }
        let now = store.ledger.financialNow
        _ = store.update("跳过固定收支", entryMotion: false, toast: "已跳过「\(row.title)」") { ledger in
            let change = try FixedFlows.skip(planID: planID, occurrence: row.date, in: ledger, now: now)
            try change.apply(to: &ledger)
        }
    }

    // MARK: 已停掉 (YHU-13)

    private func stoppedSection(_ rows: [FixedFlowArrangement], ledger: Ledger) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            HStack(spacing: DS.Space.s8) {
                Text("已停掉").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink3)
            }
            .padding(.horizontal, DS.Space.s4)
            .accessibilityAddTraits(.isHeader)

            VStack(spacing: .zero) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    stoppedRow(row, slug: ledger.plans.first { $0.id == row.id }?.iconSlug,
                               fallback: DSBrandCatalog.categoryIcon(planID: row.id, inflow: row.inflow, in: ledger), separator: index > 0)
                        .transition(appear)
                }
            }
            .padding(.horizontal, SettingsSpec.cardInset)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            // Scoped like the running list: only these rows move when one is resumed or deleted.
            .animation(DSMotion.animation(.layout, reduceMotion: reduceMotion), value: rows.map(\.id))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recurringStoppedSection")
    }

    private func stoppedRow(_ row: FixedFlowArrangement, slug: String?, fallback: DS.Icon, separator: Bool) -> some View {
        Button { stoppedChoice = row } label: {
            HStack(spacing: DS.Space.s12) {
                DSBrandTile(name: row.title, slug: slug, size: SettingsSpec.rowTile, shape: row.inflow ? .circle : .square, fallback: fallback)
                VStack(alignment: .leading, spacing: .zero) {
                    Text(row.title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink3).lineLimit(1)
                    Text(row.detail).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3).lineLimit(1)
                }
                Spacer(minLength: DS.Space.s8)
                Text((row.inflow ? "+" : "") + OverviewDisplay.money(row.amount)).dsText(DS.Font.nSpine).foregroundStyle(DS.Color.ink3)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
            }
            .frame(minHeight: SettingsSpec.subRow)
            .overlay(alignment: .topTrailing) {
                if separator {
                    DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, SettingsSpec.rowTile + DS.Space.s12)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .dsPressStyle()
        .accessibilityHint("恢复或删除")
        .accessibilityIdentifier("stoppedFixed_" + row.title)
    }

    private func resume(_ row: FixedFlowArrangement) {
        stoppedChoice = nil
        let now = store.ledger.financialNow
        _ = store.update("恢复固定收支", entryMotion: false, toast: "已恢复「\(row.title)」") { ledger in
            try FixedFlows.resume(id: row.id, in: ledger, now: now).apply(to: &ledger)
        }
    }

    /// Facts only: how many recorded bills stay, and which unsettled periods stop reminding.
    private func deleteConsequence(_ row: FixedFlowArrangement) -> String? {
        let kept = store.ledger.current.entries.count(where: { $0.planID == row.id && $0.deletedAt == nil })
        var parts: [String] = []
        if kept > 0 { parts.append("已记的 \(kept.formatted()) 笔账单保留") }
        if row.pending.count > 1 { parts.append("\(row.pending.count.formatted()) 期不再提醒") }
        else if let period = row.pending.first { parts.append(Dates.monthDay(period.date, relativeTo: store.ledger.financialNow) + "那期不再提醒") }
        return parts.isEmpty ? nil : parts.joined(separator: "，") + "。"
    }

    private func delete(_ row: FixedFlowArrangement) {
        deleting = nil
        let now = store.ledger.financialNow
        _ = store.update("删除固定收支", entryMotion: false, toast: "已删除「\(row.title)」") { ledger in
            try FixedFlows.delete(planID: row.id, in: ledger, now: now).apply(to: &ledger)
        }
    }

    private func subscriptionRow(_ plan: Plan, due: Date, isPending: Bool, now: Date, separator: Bool) -> some View {
        let days = Dates.calendar.dateComponents([.day], from: Dates.day(now), to: due).day ?? 0
        let schedule = switch plan.frequency {
        case .yearly: "每年 " + SettingsDisplay.monthDay(due)
        case .monthly: "每月 \(plan.monthlyDay ?? Dates.calendar.component(.day, from: plan.dueDate)) 日"
        // Weekly, fortnightly, quarterly, half-yearly: the same wording the plan editor uses.
        default: FixedFlowArrangement.schedule(plan.frequency, date: plan.dueDate, now: now, monthlyDay: plan.monthlyDay)
        }
        let detail = [
            (plan.inflow ? "+" : "") + OverviewDisplay.money(plan.amount),
            schedule,
            plan.installmentText(on: due),
            plan.estimated ? "大约" : nil,
            plan.autoPay ? nil : "未自动记",
            // Last: the line truncates at the tail, and the account is the one fact the editor repeats.
            plan.accountID.map { store.ledger.accountName($0) },
        ].compactMap { $0 }.joined(separator: " · ")
        let trailingText = isPending ? "待确认" : (days <= 0 ? "今天" : "\(days) 天后")
        let trailingColor: Color = isPending ? DS.Color.warnInk : DS.Color.ink
        return Button { store.requestCapture(.fixedFlow(plan.id)) } label: {
            HStack(spacing: DS.Space.s12) {
                DSBrandTile(name: plan.title, slug: plan.iconSlug, size: SettingsSpec.rowTile, shape: plan.inflow ? .circle : .square,
                            fallback: DSBrandCatalog.categoryIcon(plan.category, inflow: plan.inflow, in: store.ledger.current))
                VStack(alignment: .leading, spacing: .zero) {
                    Text(plan.title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2).lineLimit(1)
                    Text(detail).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3).lineLimit(1)
                }
                Spacer(minLength: DS.Space.s8)
                Text(trailingText).dsText(isPending ? DS.Font.tSubStrong : DS.Font.nSpine).foregroundStyle(trailingColor).lineLimit(1)
            }
            .frame(minHeight: SettingsSpec.subRow)
            .overlay(alignment: .topTrailing) {
                if separator {
                    DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, SettingsSpec.rowTile + DS.Space.s12)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }.dsPressStyle().accessibilityIdentifier("subscription_" + plan.title)
    }
}

/// 2C clean grabber-only day drawer: centered date title (no ×), tappable rows opening FixedFlowEditor (no row green buttons).
private struct RecurringDayDrawer: View {
    let day: Date
    let now: Date
    let ledger: Ledger
    let rows: [FixedFlowOccurrence]
    let openPlan: (UUID) -> Void
    let close: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @State private var motion = EntrySheetMotion(settled: false)

    private var title: String {
        let base = SettingsDisplay.monthDay(day)
        return Dates.calendar.isDate(day, inSameDayAs: now) ? "\(base) · 今天" : base
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                EntryScrimView(motion: motion, color: DS.Color.scrim, close: dismissDrawer).ignoresSafeArea()
                VStack(spacing: .zero) {
                    VStack(spacing: .zero) {
                        EntryGrabber()
                        Text(title).dsText(DS.Font.tTitle).monospacedDigit().foregroundStyle(DS.Color.ink)
                            .frame(maxWidth: .infinity, minHeight: OverviewSpec.sheetHeader)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: EntrySpec.dragMinimum, coordinateSpace: .global)
                        .onChanged { motion.drag($0) }
                        .onEnded { motion.release($0, reduced: reduced, onClose: close) })

                    if rows.isEmpty {
                        Text("0 项").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, DS.Space.s20)
                            .padding(.top, DS.Space.s8)
                            .padding(.bottom, max(DS.Space.s28, geo.safeAreaInsets.bottom + DS.Space.s20))
                    } else {
                        ViewThatFits(in: .vertical) {
                            dayList(bottom: max(DS.Space.s20, geo.safeAreaInsets.bottom + DS.Space.s12))
                            ScrollView { dayList(bottom: max(DS.Space.s20, geo.safeAreaInsets.bottom + DS.Space.s12)) }
                                .scrollIndicators(.hidden)
                        }
                    }
                }
                .frame(maxHeight: geo.size.height, alignment: .bottom)
                .fixedSize(horizontal: false, vertical: true)
                .background(DS.Color.bg)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet, style: .continuous))
                .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: close, fill: DS.Color.bg))
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, dismissDrawer)
                .accessibilityIdentifier("recurringDayDrawer")
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    private func dayList(bottom: CGFloat) -> some View {
        VStack(spacing: .zero) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                dayRow(row, separator: index > 0)
            }
        }
        .padding(.horizontal, SettingsSpec.cardInset)
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .padding(.horizontal, DS.Space.s16)
        .padding(.top, DS.Space.s8)
        .padding(.bottom, bottom)
    }

    private func dayRow(_ row: FixedFlowOccurrence, separator: Bool) -> some View {
        let plan = row.planID.flatMap { id in ledger.plans.first { $0.id == id } }
        let status: String = switch row.state {
        case .due: "待确认"
        case .paid: row.inflow ? "已收到" : "已付"
        case .upcoming: row.autoPay ? "自动" : "未自动记"
        }
        let statusColor: Color = row.state == .due ? DS.Color.warnInk : DS.Color.ink3
        let account = plan?.accountID.map { ledger.accountName($0) }
        let caption = [status, account].compactMap { $0 }.joined(separator: " · ")
        let amountText = (row.inflow ? "+" : "") + OverviewDisplay.money(row.amount)
        return Button {
            guard let planID = row.planID else { return }
            motion.close(reduced: reduced) { openPlan(planID) }
        } label: {
            HStack(spacing: DS.Space.s12) {
                DSBrandTile(name: row.title, slug: plan?.iconSlug, size: SettingsSpec.rowTile, shape: row.inflow ? .circle : .square,
                            fallback: DSBrandCatalog.categoryIcon(planID: row.planID, inflow: row.inflow, in: ledger))
                VStack(alignment: .leading, spacing: .zero) {
                    Text(row.title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1)
                    Text(caption).dsText(DS.Font.tCaption).foregroundStyle(statusColor).lineLimit(1)
                }
                Spacer(minLength: DS.Space.s8)
                Text(amountText).dsText(DS.Font.nSpine)
                    .foregroundStyle(row.inflow ? DS.Color.accentInk : DS.Color.ink)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                DSIconView(icon: .chevron, size: SettingsSpec.chevron, color: DS.Color.chevron)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: SettingsSpec.subRow)
            .overlay(alignment: .topTrailing) {
                if separator {
                    DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, SettingsSpec.rowTile + DS.Space.s12)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .dsPressStyle()
        .disabled(row.planID == nil)
        .accessibilityIdentifier("recurringDayRow_" + row.title)
    }

    private func dismissDrawer() { motion.close(reduced: reduced, onClose: close) }
}

/// Month grid with brand marks and amber pending dots on due days. Synchronous Grid prevents height bounce (#8).
struct SubscriptionCalendar: View {
    let month: Date
    let now: Date
    let ledger: Ledger
    let step: (Int) -> Void
    var selectDay: (Date) -> Void = { _ in }
    @Environment(\.dsReduceMotion) private var reduceMotion

    private struct Mark: Identifiable {
        let id: String
        let planID: UUID?
        let name: String
        let slug: String?
        let fallback: DS.Icon
        let income: Bool
        let due: Bool
    }

    var body: some View {
        let _ = SettingsRenderCounts.hit("subscriptionCalendar")
        let calendar = Dates.calendar
        let interval = calendar.dateInterval(of: .month, for: month)!
        let marks = marksByDay(in: interval)
        let cycle = Finance.cycle(in: ledger, now: now)
        // Sunday first, as every calendar in the app.
        let weeks = MonthGrid.weeks(of: interval.start, calendar: calendar)
        VStack(spacing: .zero) {
            HStack(spacing: .zero) {
                arrow(.back, label: "上个月") { step(-1) }
                Text(String(calendar.component(.year, from: month)) + " 年 \(calendar.component(.month, from: month)) 月")
                    .dsText(DS.Font.tLabelStrong).monospacedDigit().foregroundStyle(DS.Color.ink).frame(maxWidth: .infinity)
                    .contentTransition(.numericText()).accessibilityAddTraits(.isHeader)
                arrow(.chevron, label: "下个月") { step(1) }
            }.frame(height: SettingsSpec.monthHeader)
            HStack(spacing: .zero) {
                ForEach(MonthGrid.weekdaySymbols, id: \.self) { Text($0).frame(maxWidth: .infinity) }
            }.dsText(OverviewSpec.tiny).foregroundStyle(DS.Color.ink3).frame(height: SettingsSpec.weekdayRow)
            Grid(horizontalSpacing: .zero, verticalSpacing: SettingsSpec.calendarRowGap) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    GridRow {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                            if let day {
                                let date = Dates.addDays(day - 1, to: interval.start)
                                cell(day, date: date, marks: marks[day] ?? [],
                                     inCycle: date >= Dates.day(cycle.start) && date <= Dates.day(cycle.end),
                                     isToday: calendar.isDate(date, inSameDayAs: now))
                            } else {
                                // Fixed, not a minimum: a greedy blank would stretch its week to the offered height.
                                Color.clear.frame(maxWidth: .infinity).frame(height: SettingsSpec.calendarCell)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
            .animation(DSMotion.animation(.layout, reduceMotion: reduceMotion, property: .opacity), value: Set(marks.values.joined().map(\.id)))
            .id(month)
            .transition(.opacity)
        }
        .padding(.horizontal, SettingsSpec.calendarInset).padding(.top, DS.Space.s8).padding(.bottom, SettingsSpec.calendarInset)
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityIdentifier("subscriptionCalendar")
    }

    private func marksByDay(in interval: DateInterval) -> [Int: [Mark]] {
        let plansByID = Dictionary(uniqueKeysWithValues: ledger.plans.map { ($0.id, $0) })
        let occurrences = SettingsSummary.monthOccurrences(in: interval.start, ledger: ledger, now: now)
        var result: [Int: [Mark]] = [:]
        for row in occurrences.sorted(by: { lhs, rhs in
            if (lhs.state == .due) != (rhs.state == .due) { return lhs.state == .due }
            if lhs.inflow != rhs.inflow { return !lhs.inflow }
            return lhs.title < rhs.title
        }) {
            let day = Dates.calendar.component(.day, from: row.date)
            let plan = row.planID.flatMap { plansByID[$0] }
            result[day, default: []].append(Mark(id: row.id, planID: row.planID, name: row.title,
                                                 slug: plan?.iconSlug,
                                                 fallback: DSBrandCatalog.categoryIcon(planID: row.planID, inflow: row.inflow, in: ledger),
                                                 income: row.inflow, due: row.state == .due))
        }
        return result
    }

    private func cell(_ day: Int, date: Date, marks: [Mark], inCycle: Bool, isToday: Bool) -> some View {
        let hasDue = marks.contains(where: \.due)
        let fill: Color = hasDue ? DS.Color.warnSoft : (marks.isEmpty ? Color.clear : DS.Color.surface)
        let tileSize = marks.count == 1 ? SettingsSpec.calendarMarkSingle : DS.Size.brandTile
        return Button { selectDay(date) } label: {
            VStack(spacing: SettingsSpec.markGap) {
                HStack(spacing: DS.Space.s4) {
                    Text("\(day)").dsText(marks.isEmpty && !isToday ? DS.Font.tSub : DS.Font.tSubStrong).monospacedDigit()
                        .foregroundStyle(isToday ? DS.Color.accentInk : (inCycle ? DS.Color.ink : DS.Color.ink3))
                    if hasDue {
                        Circle().fill(DS.Color.warn)
                            .frame(width: SettingsSpec.calendarPendingDot, height: SettingsSpec.calendarPendingDot)
                            .accessibilityHidden(true)
                    }
                }
                if !marks.isEmpty {
                    HStack(spacing: marks.count > 1 ? -SettingsSpec.markOverlap : .zero) {
                        ForEach(Array(marks.prefix(2).enumerated()), id: \.offset) { index, mark in
                            DSBrandTile(name: mark.name, slug: mark.slug, size: tileSize, shape: mark.income ? .circle : .square,
                                        ring: index > 0 ? fill : nil, fallback: mark.fallback)
                        }
                        if marks.count > 2 {
                            Text("+\(marks.count - 2)").dsText(SettingsSpec.more).foregroundStyle(DS.Color.ink3).padding(.leading, SettingsSpec.markOverlap)
                        }
                    }
                    .transition(.opacity)
                }
            }
            .padding(.top, SettingsSpec.markTop)
            .frame(maxWidth: .infinity, minHeight: SettingsSpec.calendarCell, alignment: .top)
            .background(fill, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
            .contentShape(Rectangle())
        }
        .dsPressStyle()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day) 日" + (hasDue ? "，待确认" : "") + (marks.isEmpty ? "" : "，" + marks.map(\.name).joined(separator: "、")))
        .accessibilityIdentifier("calendarDay_\(day)")
    }

    private func arrow(_ icon: DS.Icon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            DSIconView(icon: icon, size: SettingsSpec.calendarArrow, color: DS.Color.ink3)
                .frame(width: DS.Size.tapMin, height: SettingsSpec.monthHeader).contentShape(Rectangle())
        }.dsPressStyle().accessibilityLabel(label)
    }
}

// MARK: 分类

struct CategorySettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var segment = "支出"
    @State private var open: String?
    @State private var menu: (category: String, sub: String)?
    @State private var renaming: (category: String, sub: String)?
    /// YHU-18: 添加 / 编辑分类 is a pushed page; nil name adds one.
    @State private var editingCategory: (name: String?, income: Bool)?
    @FocusState private var renameFocused: Bool
    @Environment(\.dsReduceMotion) private var reduced

    private var income: Bool { segment == "收入" }

    var body: some View {
        let _ = SettingsRenderCounts.hit("categoriesBody")
        let categories = store.ledger.current.orderedCategories(income: income)
        VStack(spacing: .zero) {
            OverviewNavigationBar(title: "分类", add: { editingCategory = (nil, income) }, addLabel: "添加分类")
            DSSegmented(options: ["支出", "收入"], selection: $segment, width: SettingsSpec.segmentWidth, identifierPrefix: "categoriesDirection_")
                .padding(.top, SettingsSpec.headerTop)
            ScrollView {
                VStack(spacing: .zero) {
                    ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                        let isOpen = open == category.name
                        let previousOpen = index > 0 && open == categories[index - 1].name
                        categoryRow(category, open: isOpen, separator: index > 0 && !isOpen && !previousOpen)
                    }
                }.padding(.horizontal, DS.Space.s16).padding(.top, DS.Space.s12).padding(.bottom, DS.Space.s28)
            }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).accessibilityIdentifier("categoriesScroll")
        }
        .background(DS.Color.bg.ignoresSafeArea())
        .overlay {
            if let menu {
                ZStack {
                    DS.Color.scrim.opacity(.zero).contentShape(Rectangle()).onTapGesture { self.menu = nil }.ignoresSafeArea()
                    DSActionMenu(items: [
                        .init(title: "改名") { self.menu = nil; renaming = menu },
                        .init(title: "删除", warning: true) {
                            self.menu = nil
                            _ = withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) {
                                store.update("删除小类") { try CategoryModel.removeSubcategory(menu.sub, from: menu.category, income: income, in: &$0) }
                            }
                        },
                    ])
                }
                .transition((reduced ? AnyTransition.opacity : .scale(scale: DSInteraction.floatScale).combined(with: .opacity))
                    .animation(DSMotion.animation(.menu, reduceMotion: reduced, property: .opacity)))
            }
        }
        .navigationDestination(isPresented: Binding(get: { editingCategory != nil }, set: { if !$0 { editingCategory = nil } })) {
            if let editingCategory { CategoryEditorPage(existingName: editingCategory.name, income: editingCategory.income) }
        }
        .onChange(of: segment) { open = nil; renaming = nil }
        .onAppear { if open == nil, let fixture = store.settingsFixture?.openCategory { open = fixture } }
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func categoryRow(_ category: YubaiCore.Category, open isOpen: Bool, separator: Bool) -> some View {
        VStack(spacing: .zero) {
            Button {
                withAnimation(DSMotion.animation(.accordion, reduceMotion: reduced)) { open = isOpen ? nil : category.name }
            } label: {
                HStack(spacing: DS.Space.s12) {
                    DSIconView(icon: category.entryIcon, size: DS.Size.icon, color: isOpen ? DS.Color.accentInk : DS.Color.ink2)
                        .frame(width: DS.Size.iconTile, height: DS.Size.iconTile)
                        .background(isOpen ? DS.Color.accentSoft : DS.Color.surface, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                    Text(category.name).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink).lineLimit(1)
                    Spacer(minLength: DS.Space.s8)
                    if !category.subcategories.isEmpty {
                        Text("\(category.subcategories.count.formatted()) 个小类").dsText(DS.Font.tPill).monospacedDigit().foregroundStyle(DS.Color.ink3)
                    }
                    DSIconView(icon: .chevron, size: SettingsSpec.categoryChevron, color: isOpen ? DS.Color.ink : DS.Color.chevron)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .animation(DSMotion.animation(.chevronRotate, reduceMotion: reduced), value: isOpen)
                        .frame(width: SettingsSpec.chevronColumn)
                }
                .padding(.leading, DS.Space.s12).padding(.trailing, SettingsSpec.cardInset)
                .frame(minHeight: DS.Size.rowCat)
                .overlay(alignment: .top) {
                    if separator {
                        DS.Color.separator.frame(height: DS.Stroke.hairline)
                            .padding(.leading, DS.Space.s12 + DS.Size.iconTile + DS.Space.s12).padding(.trailing, SettingsSpec.cardInset)
                    }
                }
                .contentShape(Rectangle())
            }
            .dsPressStyle()
            .accessibilityValue(isOpen ? "已展开" : "已收起")
            .accessibilityIdentifier("category_" + category.name)
            if isOpen {
                VStack(spacing: .zero) {
                    ForEach(category.subcategories, id: \.self) { sub in
                        if renaming?.category == category.name && renaming?.sub == sub {
                            InlineEditField(label: "改名", initial: sub, placeholder: sub, identifier: "subcategoryName",
                                            submitLabel: .done, selectsAll: true, keepsFocusAfterSave: false, showsLabel: false,
                                            metrics: .subcategory, focused: $renameFocused, commit: { name in
                                store.inlineUpdate("改名") { try CategoryModel.renameSubcategory(sub, in: category.name, to: name, income: income, ledger: &$0) }
                            }) { renaming = nil }
                            .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                        } else {
                            Text(sub).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2).lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: DS.Size.rowSub, alignment: .leading)
                                .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                                .contentShape(Rectangle())
                                .onLongPressGesture { menu = (category.name, sub) }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction(named: "改名") { renaming = (category.name, sub) }
                                .accessibilityIdentifier("subcategory_" + sub)
                        }
                    }
                    HStack(spacing: DS.Space.s12) {
                        InlineAddRow(title: "添加小类", identifier: "addSubcategory", separator: false) { name in
                            withAnimation(DSMotion.animation(.layout, reduceMotion: reduced)) {
                                store.inlineUpdate("添加小类") { try CategoryModel.addSubcategory(name, to: category.name, income: income, in: &$0) }
                            }
                        }
                        Spacer(minLength: DS.Space.s8)
                        if !category.isCatchAll {
                            Button { editingCategory = (category.name, income) } label: {
                                Text("编辑").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.ink2)
                                    .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.rowSub, alignment: .trailing)
                                    .contentShape(Rectangle())
                            }.dsPressStyle().accessibilityLabel("编辑分类").accessibilityIdentifier("editCategory_" + category.name)
                        }
                    }
                    .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                }
                .padding(.leading, DS.Space.s12 + DS.Size.iconTile + DS.Space.s12).padding(.trailing, SettingsSpec.cardInset)
                .padding(.bottom, DS.Space.s8)
                .clipped()
                .transition(.opacity)
            }
        }
        .background(isOpen ? DS.Color.raised : .clear, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .padding(.bottom, isOpen ? SettingsSpec.openGap : .zero)
    }
}

/// A short floating menu of actions; the last may be a warning.
struct DSActionMenu: View {
    struct Item: Identifiable {
        let title: String
        var warning = false
        let action: () -> Void
        var id: String { title }
    }
    let items: [Item]
    var body: some View {
        VStack(spacing: .zero) {
            ForEach(items) { item in
                Button(action: item.action) {
                    Text(item.title).dsText(DS.Font.tBody).foregroundStyle(item.warning ? DS.Color.warnInk : DS.Color.ink)
                        .dsFillWidth().frame(minHeight: DS.Size.tapMin).padding(.horizontal, DS.Space.s16).contentShape(Rectangle())
                }.dsPressStyle().accessibilityIdentifier("actionMenu_" + item.title)
            }
        }
        .padding(.vertical, HomeSpec.gap6).frame(width: DS.Size.menuW)
        .background(DS.Color.raised).clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous)).dsShadow(DS.Shadow.float)
    }
}

// MARK: 余白的 AI

struct AISettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @State private var available = false
    @State private var keyRequest = 0
    @State private var enabling = false
    @State private var keyMenu = false
    @State private var confirmingDelete = false
    @State private var testing = false

    var body: some View {
        let _ = SettingsRenderCounts.hit("aiBody")
        let preferences = store.ledger.preferences
        let share = preferences.cloudShareSettings
        VStack(spacing: .zero) {
            OverviewNavigationBar(title: "余白的 AI")
            ScrollView {
                VStack(alignment: .leading, spacing: .zero) {
                    HStack(spacing: DS.Space.s12) {
                        VStack(alignment: .leading, spacing: OverviewSpec.headingGap) {
                            Text("云端 AI").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.ink)
                            Text("DeepSeek").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                        }
                        Spacer(minLength: DS.Space.s8)
                        DSSwitch(title: "云端 AI", isOn: Binding(get: { preferences.cloudAIEnabled && available }, set: setCloud), showsTitle: false)
                            .accessibilityIdentifier("cloudAIToggle")
                    }
                    .padding(.horizontal, SettingsSpec.cardInset).frame(minHeight: SettingsSpec.aiCard)
                    .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
                    Text("云端能看到").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                        .padding(.horizontal, DS.Space.s4).frame(height: DS.Space.s28, alignment: .leading).padding(.top, SettingsSpec.shareTop)
                    DSShareChips(items: [.init(id: "amount", title: "金额", on: share.amount), .init(id: "category", title: "分类", on: share.category),
                                         .init(id: "note", title: "备注", on: share.note), .init(id: "account", title: "账户", on: share.account)],
                                 enabled: preferences.cloudAIEnabled) { id in
                        store.update("云端能看到", entryMotion: false, showToast: false) { ledger in
                            var value = ledger.preferences.cloudShareSettings
                            switch id {
                            case "amount": value.amount.toggle()
                            case "category": value.category.toggle()
                            case "note": value.note.toggle()
                            default: value.account.toggle()
                            }
                            ledger.preferences.cloudShareSettings = value
                        }
                    }
                    DSSettingsCard {
                        APIKeyRow(editRequest: keyRequest, enabling: enabling, hint: keyHint, warning: keyRowWarning,
                                  onHold: { if hasKey { keyMenu = true } }) {
                            enabling = false
                            Task { available = await keyAvailable() }
                        }
                        .accessibilityAction(named: "测试连接") { if hasKey { testKey() } }
                        .accessibilityAction(named: "删除密钥") { if hasKey { confirmingDelete = true } }
                        HStack(spacing: DS.Space.s8) {
                            Text("说话方式").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink)
                            Spacer(minLength: DS.Space.s8)
                            DSSegmented(options: ["温和", "直接"], selection: Binding(get: { preferences.tone == .direct ? "直接" : "温和" }, set: { value in
                                store.update("说话方式", entryMotion: false, showToast: false) { $0.preferences.assistantTone = value == "直接" ? .direct : nil }
                            }), width: SettingsSpec.toneWidth, identifierPrefix: "assistantTone_", compact: true)
                        }
                        .padding(.trailing, DS.Space.s12).frame(minHeight: SettingsSpec.row)
                        .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                        Button { store.navigation.tabRouteRequest = .memories } label: {
                            DSSettingsRow(icon: nil, name: "余白记得的", accessory: .link("\(store.ledger.settingsSummary.memoryCount.formatted()) 条"))
                        }.dsPressStyle().accessibilityIdentifier("openMemories")
                        Button { store.navigation.settingsSheet = .weeklyTime } label: {
                            DSSettingsRow(icon: nil, name: "每周回顾", accessory: .link(SettingsDisplay.reviewTime(preferences.reviewTime)))
                        }.dsPressStyle().accessibilityIdentifier("openWeeklyTime")
                    }.padding(.top, SettingsSpec.groupGap)
                }
                .padding(.horizontal, DS.Space.s16).padding(.top, DS.Space.s8).padding(.bottom, DS.Space.s28)
            }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).accessibilityIdentifier("aiSettingsScroll")
        }
        .background(DS.Color.bg.ignoresSafeArea())
        .overlay {
            if keyMenu {
                ZStack {
                    DS.Color.scrim.opacity(.zero).contentShape(Rectangle()).onTapGesture { keyMenu = false }.ignoresSafeArea()
                    DSActionMenu(items: [
                        .init(title: "测试连接") { keyMenu = false; testKey() },
                        .init(title: "删除密钥", warning: true) { keyMenu = false; confirmingDelete = true },
                    ])
                }
                .transition((reduced ? AnyTransition.opacity : .scale(scale: DSInteraction.floatScale).combined(with: .opacity))
                    .animation(DSMotion.animation(.menu, reduceMotion: reduced, property: .opacity)))
            }
            if confirmingDelete {
                SettingsConfirm(consequence: "删除后云端 AI 关闭。", action: "删除", cancel: { confirmingDelete = false }, confirm: deleteKey)
            }
        }
        .task(id: [preferences.cloudAIEnabled, IntelligenceRuntime.cloud.hasKeychainKey]) { available = await keyAvailable() }
        .onAppear {
            switch store.settingsFixture {
            case .aiKey?: keyRequest &+= 1
            case .aiKeyDelete?: confirmingDelete = true
            default: break
            }
        }
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var keyRowWarning: String? {
        guard store.settingsFixture == nil, IntelligenceRuntime.cloud.hasKeychainKey else { return nil }
        return IntelligenceRuntime.cloud.keyHealth.rowWarning
    }

    private var keyHint: String {
        let key: String?
        if let fixture = store.settingsFixture { key = fixture.apiKey }
        else { key = IntelligenceRuntime.cloud.hasKeychainKey ? IntelligenceRuntime.cloud.configuration?.apiKey : nil }
        guard let key, key.count > SettingsSpec.keyPrefix + SettingsSpec.keySuffix else { return "未填" }
        return String(key.prefix(SettingsSpec.keyPrefix)) + "…" + String(key.suffix(SettingsSpec.keySuffix))
    }

    /// Whether a key is saved, through the same provider the router uses; no request is sent.
    private func keyAvailable() async -> Bool {
        var preferences = store.ledger.preferences
        preferences.cloudAIEnabled = true
        if let fixture = store.settingsFixture {
            return await DeepSeekProvider.configured(preferences: preferences, feature: .answers,
                                                     keyStore: APIKeyStore(storage: FixtureKeyStorage(key: fixture.apiKey)), environment: [:]).availability() == .available
        }
        let frozen = preferences
        return await Task.detached(priority: .utility) {
            await DeepSeekProvider.configured(preferences: frozen, feature: .answers).availability() == .available
        }.value
    }

    private var hasKey: Bool { store.settingsFixture.map(\.hasSavedKey) ?? IntelligenceRuntime.cloud.hasKeychainKey }

    private func testKey() {
        guard !testing else { return }
        if store.settingsFixture != nil { store.navigation.toast = "连接正常"; return }
        guard let config = IntelligenceRuntime.cloud.configuration else { return }
        testing = true
        Task {
            defer { testing = false }
            let result = await DeepSeekClient(configuration: config).verifyKey()
            IntelligenceRuntime.cloud.recordKeyCheck(result)
            if case .connected = result {
                store.ask.clearFailure()
                store.navigation.toast = "连接正常"
            } else {
                store.navigation.toast = APIKeyRow.reason(result)
            }
        }
    }

    private func deleteKey() {
        confirmingDelete = false
        Task {
            if store.settingsFixture == nil {
                do { try await Task.detached(priority: .userInitiated) { try APIKeyStore.shared.delete() }.value }
                catch { store.navigation.error = error.localizedDescription; return }
                IntelligenceRuntime.cloud.clearUnavailable()
                IntelligenceRuntime.cloud.refresh(); await IntelligenceRuntime.cloud.waitForRefresh()
            }
            store.ask.clearFailure()
            store.update("云端 AI", entryMotion: false, showToast: false) { $0.preferences.cloudAIEnabled = false }
            available = await keyAvailable()
        }
    }

    private func setCloud(_ on: Bool) {
        if on && !available { enabling = true; keyRequest &+= 1; return }
        if on {
            IntelligenceRuntime.cloud.clearUnavailable()
            store.ask.clearFailure()
        }
        store.update("云端 AI", entryMotion: false, showToast: false) { $0.preferences.cloudAIEnabled = on }
    }
}

// MARK: 编辑账户

struct AccountEditView: View {
    let accountID: UUID
    @Environment(AppStore.self) private var store
    @State private var confirmingArchive = false

    var body: some View {
        let _ = SettingsRenderCounts.hit("accountEditBody")
        if let account = store.ledger.accounts.first(where: { $0.id == accountID }) {
            let type = AccountType.of(account)
            VStack(spacing: .zero) {
                OverviewNavigationBar(title: "编辑账户")
                ScrollView {
                    VStack(spacing: SettingsSpec.groupGap) {
                        DSSettingsCard(leading: DS.Space.s16) {
                            InlineEditRow(label: "名称", value: account.name, identifier: "editAccountName") { name in
                                if let reason = AccountFormCheck.nameProblem(name, excluding: accountID, in: store.ledger.current)?.message { return .problem(reason) }
                                return store.inlineUpdate("名称") { try Accounts.update(accountID, .init(name: name), in: &$0, now: Dates.now) }
                            }
                            row("类型", type.title, id: "editAccountType") { store.navigation.settingsSheet = .accountType(accountID) }
                        }
                        if account.kind == .credit {
                            DSSettingsCard(leading: DS.Space.s16) {
                                row("额度", OverviewDisplay.money(account.creditLimit), first: true, id: "editAccountLimit") { store.navigation.settingsSheet = .accountLimit(accountID) }
                                row("账单日", account.creditStatementDay.map { "每月 \($0) 日" } ?? "未设", id: "editAccountStatement") { store.navigation.settingsSheet = .accountDay(accountID, statement: true) }
                                row("还款日", account.creditPaymentDay.map { "每月 \($0) 日" } ?? "未设", id: "editAccountPayment") { store.navigation.settingsSheet = .accountDay(accountID, statement: false) }
                            }
                        }
                        DSSettingsCard(leading: DS.Space.s16) {
                            row(account.kind == .investment ? "现值" : "余额", OverviewDisplay.money(store.ledger.balance(account)), first: true, ink: true, id: "editAccountBalance") {
                                store.openAccountValuation(account.kind == .investment ? .invest(accountID) : .reconcile(accountID))
                            }
                        }
                        if !account.archived {
                            Button { askToArchive() } label: {
                                Text("归档这个账户").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.warnInk)
                                    .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH).dsPill(DS.Color.surface)
                            }.dsPressStyle().accessibilityIdentifier("archiveAccount")
                        }
                    }
                    .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s8).padding(.bottom, DS.Space.s28)
                }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).accessibilityIdentifier("accountEditScroll")
            }
            .background(DS.Color.bg.ignoresSafeArea())
            .overlay {
                if confirmingArchive {
                    SettingsConfirm(consequence: archiveConsequence, action: "归档",
                                    cancel: { confirmingArchive = false }) {
                        confirmingArchive = false
                        // What the line above said happens is what this does: clear the balance, stop the flows (YHU-34).
                        if store.update("归档账户", entryMotion: false, {
                            try Accounts.archive(accountID, clearBalance: true, stopFixedFlows: true, in: &$0, now: store.ledger.financialNow)
                        }) {
                            store.navigation.dismissedAccountID = accountID
                        }
                    }
                }
            }
            .dsEdgeSwipeBack()
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
    }

    /// The last cash account cannot go; anything else in the way is said in the confirmation and dealt with by it.
    private func askToArchive() {
        let blocks = Accounts.archiveBlocks(accountID, in: store.ledger.current, now: store.ledger.financialNow)
        if blocks.contains(.lastCashAccount) {
            store.navigation.error = "这是最后一个现金账户，先添加另一个再归档。"
            return
        }
        confirmingArchive = true
    }

    private var archiveConsequence: String {
        var lines = ["归档后不再出现在资产和记一笔里，账目保留。"]
        for block in Accounts.archiveBlocks(accountID, in: store.ledger.current, now: store.ledger.financialNow) {
            switch block {
            case .balance(let value):
                let investment = store.ledger.current.accounts.first { $0.id == accountID }?.kind == .investment
                lines.append(investment ? "现值 " + OverviewDisplay.money(value) + " 会清零。" : "余额 " + OverviewDisplay.money(value) + " 会记一笔调整清零。")
            case .fixedFlows(let titles): lines.append("「" + titles.joined(separator: "」「") + "」会停掉。")
            case .lastCashAccount: break
            }
        }
        return lines.joined(separator: "\n")
    }

    private func row(_ name: String, _ value: String, first: Bool = false, ink: Bool = false, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Space.s8) {
                Text(name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink)
                Spacer(minLength: DS.Space.s8)
                Text(value).dsText(DS.Font.tBody).monospacedDigit().foregroundStyle(ink ? DS.Color.ink : DS.Color.ink3)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                DSIconView(icon: .chevron, size: SettingsSpec.chevron, color: DS.Color.chevron)
            }
            .padding(.trailing, SettingsSpec.cardInset).frame(minHeight: SettingsSpec.row)
            .overlay(alignment: .top) { if !first { DS.Color.separator.frame(height: DS.Stroke.hairline) } }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }.dsPressStyle().accessibilityIdentifier(id)
    }
}

/// A destructive confirmation: one consequence line, the action and 取消.
struct SettingsConfirm: View {
    let consequence: String
    let action: String
    let cancel: () -> Void
    let confirm: () -> Void
    @State private var shown = false
    @Environment(\.dsReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            DS.Color.scrim.ignoresSafeArea().onTapGesture(perform: cancel)
            VStack(spacing: DS.Space.s16) {
                Text(consequence).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: DS.Space.s8) {
                    Button(action: confirm) {
                        Text(action).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.warnInk)
                            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH).dsPill(DS.Color.warnSoft)
                    }.dsPressStyle().accessibilityIdentifier("confirmAction")
                    DSButton("取消", kind: .secondary, action: cancel).accessibilityIdentifier("confirmCancel")
                }
            }
            .padding(DS.Space.s20)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .dsShadow(DS.Shadow.float)
            .padding(.horizontal, DS.Space.s28)
            .scaleEffect(shown || reduceMotion ? 1 : DSInteraction.floatScale)
            .opacity(shown ? 1 : .zero)
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, cancel)
        }
        .onAppear { withAnimation(DSMotion.animation(.popIn, reduceMotion: reduceMotion, property: .opacity)) { shown = true } }
    }
}

/// 心愿与回顾: the three pages, then when the weekly letter reminds.
struct WishesHubView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var notificationsDenied = false

    var body: some View {
        let ledger = store.ledger.current
        VStack(spacing: .zero) {
            OverviewNavigationBar(title: "心愿与回顾")
            ScrollView {
                DSSettingsCard {
                    row(.heart, "心愿单", "\(WishesHub.wishCount(in: ledger)) 件", first: true, id: "openWishlist") { store.navigation.tabRouteRequest = .wishlist }
                    row(.mail, "每周来信", WishesHub.lastLetter(in: ledger).map(SettingsDisplay.monthDay) ?? "", id: "openWeekly") { store.navigation.tabRouteRequest = .weekly(nil) }
                    row(.compass, "消费观", "\(WishesHub.valueCount(in: ledger)) 条", id: "openProfile") { store.navigation.tabRouteRequest = .profile }
                }.padding(.horizontal, DS.Space.s16).padding(.top, DS.Space.s4)
                DSSettingsCard {
                    DSSettingsRow(icon: nil, name: "来信提醒", accessory: .toggle(reminder), separator: false)
                        .disabled(store.navigation.updatingWeeklyPush)
                        .accessibilityIdentifier("weeklyLetterReminder")
                    Button { store.navigation.settingsSheet = .weeklyTime } label: {
                        DSSettingsRow(icon: nil, name: "时间", accessory: .link(SettingsDisplay.reviewTime(ledger.preferences.reviewTime)))
                    }.dsPressStyle().accessibilityIdentifier("openWeeklyTime")
                }.padding(.horizontal, DS.Space.s16).padding(.top, SettingsSpec.groupGap)
            }.scrollIndicators(.hidden)
        }
        .task { await refreshNotifications() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refreshNotifications() } } }
        .background(DS.Color.bg.ignoresSafeArea())
        .dsEdgeSwipeBack()
        .accessibilityIdentifier("wishesHubPage")
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func row(_ icon: DS.Icon, _ name: String, _ value: String, first: Bool = false, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            DSSettingsRow(icon: icon, name: name, accessory: .link(value), separator: !first)
        }.dsPressStyle().accessibilityIdentifier(id)
    }

    /// Off while iOS has notifications off for 余白; turning it on then asks to open Settings.
    private var reminder: Binding<Bool> {
        Binding(get: { !notificationsDenied && store.ledger.preferences.weeklyLetterPush }, set: { value in
            if notificationsDenied { store.navigation.error = "通知没开"; return }
            Task { await store.setWeeklyLetterPush(value); await refreshNotifications() }
        })
    }

    private func refreshNotifications() async {
        #if os(iOS)
        notificationsDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        #endif
    }
}

/// 设置 › 账户: the same accounts and balances as 全景 · 资产, pushed with its own back; archived accounts
/// follow under 已归档, each one tap from coming back (YHU-34).
struct SettingsAccountsPage: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: .zero) {
            OverviewNavigationBar(title: "账户")
            ScrollView {
                VStack(spacing: SettingsSpec.groupGap) {
                    AssetsView()
                    archivedAccounts
                }.padding(.horizontal, DS.Space.s20).padding(.bottom, DS.Space.s28)
            }.scrollIndicators(.hidden)
        }
        .background(DS.Color.bg.ignoresSafeArea())
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }
    @ViewBuilder private var archivedAccounts: some View {
        let archived = store.ledger.current.archivedAccounts
        if !archived.isEmpty {
            VStack(alignment: .leading, spacing: .zero) {
                Text("已归档").dsText(DS.Font.tBody).fontWeight(.semibold).foregroundStyle(DS.Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .frame(height: DS.Size.chipH)
                VStack(spacing: .zero) {
                    ForEach(Array(archived.enumerated()), id: \.element.id) { index, account in
                        HStack(spacing: DS.Space.s12) {
                            DSIconView(icon: account.kind.icon, size: DS.Size.icon, color: DS.Color.ink3)
                            Text(account.name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink3).lineLimit(1)
                            Spacer(minLength: .zero)
                            Button { restore(account) } label: {
                                Text("恢复").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.accentInk)
                                    .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin).contentShape(Rectangle())
                            }.dsPressStyle().accessibilityLabel("恢复" + account.name)
                                .accessibilityIdentifier("restoreAccount_" + account.name)
                        }
                        .frame(minHeight: OverviewSpec.accountRowHeight)
                        .overlay(alignment: .top) {
                            if index > 0 { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                        }
                    }
                }.padding(.horizontal, DS.Space.s16).dsSurface(DS.Color.raised, radius: DS.Radius.m)
            }.accessibilityIdentifier("archivedAccounts")
        }
    }

    private func restore(_ account: Account) {
        let now = store.ledger.financialNow
        if store.update("恢复账户", entryMotion: false, showToast: false, { try Accounts.unarchive(account.id, in: &$0, now: now) }) {
            store.navigation.toast = "已恢复「\(account.name)」"
        }
    }
}
