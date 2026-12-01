import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Spend-Savings: the one 存着 number, the two ways it moves, and every move so far.
struct ReserveView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dsReduceMotion) private var reduceMotion
    @State private var moving: SavingsTransfer.Direction?

    var body: some View {
        let funds = store.ledger.funds
        // 这个月要攒 still being collected is not 存着 yet; the formula shows it on its own line.
        let lines = store.ledger.reserve.lines.filter {
            if case .monthly(_, let pending) = $0.kind { return !pending }
            return true
        }
        ZStack {
            ReservePage(total: funds.fixedSavingsTotal, lines: lines, hidden: store.ledger.preferences.hideAmounts,
                        canTake: funds.fixedSavingsTotal > 0, canPut: funds.available > 0,
                        back: { dismiss() }, move: { moving = $0 })
                .accessibilityHidden(moving != nil)
                .allowsHitTesting(moving == nil)
            if let moving {
                AmountKeypadOverlay(title: moving == .take ? "拿来花" : "存进去", initial: 0, identifier: "reserveKeypad",
                                    close: { self.moving = nil }, commit: { commit($0, moving) })
                    .id(moving)
            }
        }
        .dsEdgeSwipeBack()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func commit(_ amount: Int64?, _ direction: SavingsTransfer.Direction) -> Bool {
        guard let amount, amount > 0 else { return false }
        return store.update(direction == .take ? "拿来花" : "存进去", entryMotion: false) {
            try Reserve.transfer(direction, amount: amount, in: &$0, now: store.ledger.financialNow)
        }
    }
}

private struct ReservePage: View {
    @Environment(\.dsReduceMotion) private var reduceMotion
    let total: Int64
    let lines: [ReserveLine]
    let hidden: Bool
    let canTake: Bool
    let canPut: Bool
    let back: () -> Void
    let move: (SavingsTransfer.Direction) -> Void

    var body: some View {
        VStack(spacing: .zero) {
            navigation
            ScrollView {
                VStack(alignment: .leading, spacing: .zero) {
                    Text(HomeDisplay.money(total, hidden: hidden))
                        .dsText(DS.Font.nHero, maxScale: HomeSpec.heroMaxScale).foregroundStyle(DS.Color.ink)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.heroMinimumScale)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .animation(DSMotion.animation(.number, reduceMotion: reduceMotion), value: total)
                        .accessibilityLabel("存着，" + (hidden ? "金额已隐藏" : HomeDisplay.money(total, hidden: false)))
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
                    ReserveLineRow(line: line, hidden: hidden).accessibilityIdentifier("reserveLine_\(index)")
                }
            }.dsSurface(DS.Color.raised, radius: DS.Radius.m)
        }
    }
}

struct ReserveLineRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let line: ReserveLine
    let hidden: Bool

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
            Text(HomeDisplay.signed(line.amount, hidden: hidden)).dsText(HomeSpec.factAmount)
                .foregroundStyle(line.amount > 0 ? DS.Color.accentInk : DS.Color.ink)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .frame(maxWidth: stacked ? .infinity : nil, alignment: .leading)
        }.padding(.horizontal, DS.Space.s16).padding(.vertical, HomeSpec.formulaCardVertical)
            .frame(minHeight: HomeSpec.factRow)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(date + "，" + title + "，" + (hidden ? "金额已隐藏" : HomeDisplay.signed(line.amount, hidden: false)))
    }
}
