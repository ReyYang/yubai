import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Spend-Savings (YHU-8): the one 存着 number, the two ways it moves, and every move so far.
struct ReserveView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var moving: SavingsTransfer.Direction?

    var body: some View {
        let ledger = store.ledger.current
        let now = store.ledger.financialNow
        let funds = store.ledger.funds
        let canPut = funds.available > 0
        // 这个月要攒 still being collected is not 存着 yet; the formula shows it on its own line.
        let lines = store.ledger.reserve.lines.filter {
            if case .monthly(_, let pending) = $0.kind { return !pending }
            return true
        }
        ZStack {
            ReservePage(total: funds.fixedSavingsTotal, lines: lines,
                        canTake: funds.fixedSavingsTotal > 0, canPut: canPut,
                        back: { dismiss() },
                        move: { moving = $0 },
                        deleteTransfer: deleteTransfer)
                .accessibilityHidden(moving != nil)
                .allowsHitTesting(moving == nil)
            if let moving {
                AmountKeypadOverlay(
                    title: moving == .take ? "拿来花" : "存进去",
                    initial: 0,
                    identifier: "reserveKeypad",
                    canSaveAmount: { amount in
                        Reserve.transferPreview(ledger, direction: moving, amount: amount,
                                                allocation: .extra, now: now).valid
                    },
                    close: { self.moving = nil },
                    commit: { commit($0, moving) }
                ) { enteredAmount in
                    transferAccessory(ledger: ledger, now: now, direction: moving,
                                      amount: enteredAmount, available: funds.available)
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
    private func transferAccessory(ledger: Ledger, now: Date, direction: SavingsTransfer.Direction,
                                   amount: Int64, available: Int64) -> some View {
        if amount > 0 {
            let preview = Reserve.transferPreview(ledger, direction: direction, amount: amount,
                                                  allocation: .extra, now: now)
            Text(transferSummary(preview, direction: direction, available: available))
                .dsText(DS.Font.tCaption).monospacedDigit()
                .foregroundStyle(preview.valid ? DS.Color.ink2 : DS.Color.warnInk)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .padding(.horizontal, DS.Space.s12).padding(.vertical, DS.Space.s4)
                .dsPill(preview.valid ? DS.Color.surface : DS.Color.warnSoft)
                .padding(.top, DS.Space.s4)
                .accessibilityIdentifier("reservePutBackPreview")
        }
    }

    private func transferSummary(_ preview: Reserve.TransferPreview,
                                 direction: SavingsTransfer.Direction,
                                 available: Int64) -> String {
        guard preview.valid else {
            if direction == .take { return "存着不足" }
            return available > 0
                ? "还能花不足（最多 " + Money.text(available, currency: false) + "）"
                : "还能花不足"
        }
        return "存着 " + Money.text(preview.savedAfter, currency: false)
            + " · 还能花 " + Money.text(preview.availableAfter, currency: false)
    }

    private func commit(_ amount: Int64?, _ direction: SavingsTransfer.Direction) -> Bool {
        guard let amount, amount > 0 else { return false }
        let toast = (direction == .take ? "已拿来花 " : "已存进去 ") + Money.text(amount, currency: false)
        return store.update(direction == .take ? "拿来花" : "存进去", entryMotion: false, toast: toast) {
            try Reserve.transfer(direction, amount: amount, allocation: .extra,
                                 in: &$0, now: store.ledger.financialNow)
        }
    }

    private func deleteTransfer(_ transferID: UUID, title: String) {
        _ = store.update("删除存取记录", entryMotion: false, toast: "已删除「\(title)」") {
            try Reserve.undoTransfer(transferID, in: &$0, now: store.ledger.financialNow)
        }
    }
}

private struct ReservePage: View {
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    let total: Int64
    let lines: [ReserveLine]
    let canTake: Bool
    let canPut: Bool
    let back: () -> Void
    let move: (SavingsTransfer.Direction) -> Void
    let deleteTransfer: (UUID, String) -> Void

    var body: some View {
        VStack(spacing: .zero) {
            navigation
            List {
                header
                    .padding(.horizontal, DS.Space.s20)
                    .padding(.top, DS.Space.s8)
                    .dsPlainRow()
                if !lines.isEmpty {
                    Text("记录").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.ink2)
                        .padding(.horizontal, DS.Space.s20)
                        .padding(.top, DS.Space.s28)
                        .padding(.bottom, DS.Space.s8)
                        .accessibilityAddTraits(.isHeader)
                        .dsPlainRow()
                    ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                        ReserveLineRow(line: line)
                            .overlay(alignment: .top) {
                                if index > 0 {
                                    DS.Color.separator.frame(height: DS.Stroke.hairline)
                                        .padding(.leading, DS.Space.s16)
                                }
                            }
                            .accessibilityIdentifier("reserveLine_\(index)")
                            .dsCardRow(first: index == 0, last: index == lines.count - 1, inset: DS.Space.s20)
                            .modifier(ReserveLineSwipe(line: line, scale: displayScale, delete: deleteTransfer))
                    }
                }
                Color.clear.frame(height: DS.Space.s20).dsPlainRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, .zero)
        }.background(DS.Color.bg.ignoresSafeArea())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reservePage")
    }

    private var header: some View {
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
        }.dsFillWidth()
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
}

private struct ReserveLineSwipe: ViewModifier {
    let line: ReserveLine
    let scale: CGFloat
    let delete: (UUID, String) -> Void

    private var transferID: UUID? {
        if case .transfer(let id, _) = line.kind { return id }
        return nil
    }

    func body(content: Content) -> some View {
        if let transferID {
            let label = ReserveLineRow.displayTitle(for: line)
            content
                .nativeSwipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) { delete(transferID, label) } label: {
                        Label { Text("删除") } icon: { DS.Icon.delete.templateImage(size: HomeSpec.swipeIcon, scale: scale) }
                    }.tint(DS.Color.warnStrong)
                }
                .accessibilityActions {
                    Button("删除") { delete(transferID, label) }
                }
        } else {
            content
        }
    }
}

struct ReserveLineRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let line: ReserveLine

    static func displayTitle(for line: ReserveLine) -> String {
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

    private var title: String { Self.displayTitle(for: line) }
    private var isTruncated: Bool { line.id.hasPrefix("truncated:") }

    var body: some View {
        let date = BudgetPageDate.text(line.date)
        let stacked = textSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.s4))
            : AnyLayout(HStackLayout(spacing: DS.Space.s8))
        let amountColor = line.amount > 0 ? DS.Color.accentInk : isTruncated ? DS.Color.warnInk : DS.Color.ink
        layout {
            VStack(alignment: .leading, spacing: .zero) {
                Text(title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1).truncationMode(.tail)
                    .accessibilityIdentifier("truncatableName")
                Text(date).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
            }.dsFillWidth()
            Text(HomeDisplay.signed(line.amount)).dsText(HomeSpec.factAmount)
                .foregroundStyle(amountColor)
                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .frame(maxWidth: stacked ? .infinity : nil, alignment: .leading)
        }.padding(.horizontal, DS.Space.s16).padding(.vertical, HomeSpec.formulaCardVertical)
            .frame(minHeight: HomeSpec.factRow)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(date + "，" + title + "，" + (HomeDisplay.signed(line.amount)))
    }
}
