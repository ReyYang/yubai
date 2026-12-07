import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Spend-Savings: the one 存着 number, the two ways it moves, and every move so far.
struct ReserveView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsReduceMotion) private var reduceMotion
    @State private var moving: SavingsTransfer.Direction?
    @State private var putBackAllocation: SavingsTransfer.PutBackAllocation = .cyclePlan

    var body: some View {
        let ledger = store.ledger.current
        let now = store.ledger.financialNow
        let funds = store.ledger.funds
        let asksChoice = Reserve.needsPutBackAllocationChoice(ledger, now: now)
        let effectiveAllocation: SavingsTransfer.PutBackAllocation = asksChoice ? putBackAllocation : .extra
        let canPut = funds.available > 0
            || (funds.spendable.remainingSaving > 0 && funds.spendable.rawR + funds.spendable.remainingSaving > 0)
        // 这个月要攒 still being collected is not 存着 yet; the formula shows it on its own line.
        let lines = store.ledger.reserve.lines.filter {
            if case .monthly(_, let pending) = $0.kind { return !pending }
            return true
        }
        ZStack {
            ReservePage(total: funds.fixedSavingsTotal, lines: lines,
                        canTake: funds.fixedSavingsTotal > 0, canPut: canPut,
                        back: { dismiss() }, move: { direction in
                            if direction == .putBack { putBackAllocation = .cyclePlan }
                            moving = direction
                        })
                .accessibilityHidden(moving != nil)
                .allowsHitTesting(moving == nil)
            if let moving {
                AmountKeypadOverlay(
                    title: moving == .take ? "拿来花" : "存进去",
                    initial: 0,
                    identifier: "reserveKeypad",
                    canSaveAmount: { amount in
                        Reserve.transferPreview(ledger, direction: moving, amount: amount,
                                                allocation: moving == .putBack ? effectiveAllocation : .extra,
                                                now: now).valid
                    },
                    close: { self.moving = nil },
                    commit: { commit($0, moving, allocation: moving == .putBack ? effectiveAllocation : .extra) }
                ) { enteredAmount in
                    if moving == .putBack {
                        putBackAccessory(ledger: ledger, now: now, amount: enteredAmount,
                                         asksChoice: asksChoice, allocation: effectiveAllocation)
                    }
                }
                .id(moving)
            }
        }
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    @ViewBuilder
    private func putBackAccessory(ledger: Ledger, now: Date, amount: Int64,
                                  asksChoice: Bool, allocation: SavingsTransfer.PutBackAllocation) -> some View {
        VStack(spacing: DS.Space.s8) {
            if amount > 0 {
                let preview = Reserve.transferPreview(ledger, direction: .putBack, amount: amount,
                                                      allocation: allocation, now: now)
                Text(putBackSummary(preview, allocation: allocation))
                    .dsText(DS.Font.tCaption).monospacedDigit()
                    .foregroundStyle(preview.valid ? DS.Color.ink2 : DS.Color.warnInk)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                    .padding(.horizontal, DS.Space.s12).padding(.vertical, DS.Space.s4)
                    .dsPill(preview.valid ? DS.Color.surface : DS.Color.warnSoft)
                    .accessibilityIdentifier("reservePutBackPreview")
            }
            if asksChoice {
                DSSegmented(choices: [(.cyclePlan, "计入本月计划"), (.extra, "额外存入")],
                            selection: $putBackAllocation,
                            width: nil,
                            identifier: { $0 == .cyclePlan ? "putBackPlan" : "putBackExtra" })
                    .accessibilityIdentifier("reservePutBackAllocation")
            }
        }
        .padding(.top, DS.Space.s4)
        .animation(DSMotion.animation(.layout, reduceMotion: reduceMotion), value: asksChoice)
    }

    private func putBackSummary(_ preview: Reserve.TransferPreview,
                                allocation: SavingsTransfer.PutBackAllocation) -> String {
        guard preview.valid else { return "还能花不足" }
        var parts = ["存着 " + Money.text(preview.savedAfter, currency: false)]
        if allocation == .cyclePlan {
            parts.append("剩余要存 " + Money.text(preview.remainingSavingAfter, currency: false))
            if preview.availableAfter != preview.availableBefore {
                parts.append("还能花 " + Money.text(preview.availableAfter, currency: false))
            }
        } else {
            parts.append("还能花 " + Money.text(preview.availableAfter, currency: false))
        }
        return parts.joined(separator: " · ")
    }

    private func commit(_ amount: Int64?, _ direction: SavingsTransfer.Direction,
                        allocation: SavingsTransfer.PutBackAllocation) -> Bool {
        guard let amount, amount > 0 else { return false }
        return store.update(direction == .take ? "拿来花" : "存进去", entryMotion: false) {
            try Reserve.transfer(direction, amount: amount, allocation: allocation,
                                 in: &$0, now: store.ledger.financialNow)
        }
    }
}

private struct ReservePage: View {
    @Environment(\.dsReduceMotion) private var reduceMotion
    let total: Int64
    let lines: [ReserveLine]
    let canTake: Bool
    let canPut: Bool
    let back: () -> Void
    let move: (SavingsTransfer.Direction) -> Void

    var body: some View {
        VStack(spacing: .zero) {
            navigation
            ScrollView {
                VStack(alignment: .leading, spacing: .zero) {
                    Text(Money.text(total, currency: false))
                        .dsText(DS.Font.nHero, maxScale: HomeSpec.heroMaxScale).foregroundStyle(DS.Color.ink)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.heroMinimumScale)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .animation(DSMotion.animation(.number, reduceMotion: reduceMotion), value: total)
                        .accessibilityLabel("存着，" + (Money.text(total, currency: false)))
                        .accessibilityIdentifier("reserveTotal")
                    HStack(spacing: DS.Space.s12) {
                        button("拿来花", enabled: canTake, identifier: "reserveTake") { move(.take) }
                        button("存进去", enabled: canPut, identifier: "reservePut") { move(.putBack) }
                    }.padding(.top, DS.Space.s16)
                    if !lines.isEmpty { history.padding(.top, DS.Space.s28) }
                }.dsFillWidth().padding(.top, DS.Space.s8)
            }
            .contentMargins(.horizontal, DS.Space.s20)
            .contentMargins(.bottom, DS.Space.s20)
        }.background(DS.Color.bg.ignoresSafeArea())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reservePage")
    }

    private var navigation: some View {
        ZStack {
            Text("存着").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: back) {
                    DSIconView(icon: .back, size: HomeSpec.navIcon, color: DS.Color.ink)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                }.dsPressStyle().accessibilityLabel("返回").accessibilityIdentifier("BackButton")
                Spacer(minLength: .zero)
            }
        }.padding(.horizontal, DS.Space.s20).frame(minHeight: DS.Size.tapMin)
    }

    private func button(_ title: String, enabled: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).dsText(DS.Font.tBody).fontWeight(.semibold).lineLimit(1).foregroundStyle(DS.Color.ink)
                .frame(maxWidth: .infinity, minHeight: DS.Size.ctaH)
                .dsPill(DS.Color.surface)
                .opacity(enabled ? 1 : DSInteraction.reducedPressOpacity)
        }.dsPressStyle().disabled(!enabled).accessibilityIdentifier(identifier)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            Text("记录").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink2)
                .padding(.horizontal, DS.Space.s4).accessibilityAddTraits(.isHeader)
            LazyVStack(spacing: .zero) {
                ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                    if index > 0 { DS.Color.separator.frame(height: DS.Stroke.hairline).padding(.leading, DS.Space.s16) }
                    ReserveLineRow(line: line).accessibilityIdentifier("reserveLine_\(index)")
                }
            }.dsSurface(DS.Color.raised, radius: DS.Radius.m)
        }
    }
}

struct ReserveLineRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let line: ReserveLine

    private var title: String {
        if !line.title.isEmpty, line.paybackID == nil { return line.title }
        switch line.kind {
        case .monthly(let cycleStart, let pending):
            return pending ? "这个月要攒" : "\(Dates.calendar.component(.month, from: cycleStart)) 月要攒"
        case .leftover: return "剩下的"
        case .cover: return "补超支"
        case .adjust: return "调整"
        case .income, .purchase: return "存着"
        case .transfer(_, let direction): return direction == .take ? "拿来花" : "存进去"
        }
    }

    var body: some View {
        let date = BudgetPageDate.text(line.date)
        let stacked = textSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.s4))
            : AnyLayout(HStackLayout(spacing: DS.Space.s8))
        layout {
            VStack(alignment: .leading, spacing: .zero) {
                Text(title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1).truncationMode(.tail)
                    .accessibilityIdentifier("truncatableName")
                Text(date).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
            }.dsFillWidth()
            Text(HomeDisplay.signed(line.amount)).dsText(HomeSpec.factAmount)
                .foregroundStyle(line.amount > 0 ? DS.Color.accentInk : DS.Color.ink)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .frame(maxWidth: stacked ? .infinity : nil, alignment: .leading)
        }.padding(.horizontal, DS.Space.s16).padding(.vertical, HomeSpec.formulaCardVertical)
            .frame(minHeight: HomeSpec.factRow)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(date + "，" + title + "，" + (HomeDisplay.signed(line.amount)))
    }
}
