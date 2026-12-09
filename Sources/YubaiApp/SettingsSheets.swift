import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

/// Every settings, account and first-open sheet. One stable root host presents them.
enum SettingsSheet: Hashable, Identifiable {
    case cycle, saving, appearance, export, apiKey(enabling: Bool), weeklyTime
    case addCategory(income: Bool), editCategory(name: String, income: Bool), addSubcategory(category: String, income: Bool)
    case renameSubcategory(category: String, sub: String, income: Bool)
    case captureCard(String), captureMerchant(String), captureAddCard
    case accountAdd(AccountType?, onboarding: Bool)
    case accountName(UUID), accountType(UUID), accountLimit(UUID), accountDay(UUID, statement: Bool)
    case onboardBalance(UUID)
    var id: Self { self }
}

/// The six account types offered when adding an account.
enum AccountType: String, CaseIterable, Hashable, Identifiable {
    case debit, credit, alipay, wechat, cash, investment
    var id: String { rawValue }
    var title: String {
        switch self {
        case .debit: "储蓄卡"; case .credit: "信用卡"; case .alipay: "支付宝"
        case .wechat: "微信"; case .cash: "现金"; case .investment: "投资"
        }
    }
    var defaultName: String {
        switch self {
        case .wechat: "微信零钱"
        default: title
        }
    }
    var kind: AccountKind {
        switch self {
        case .debit: .bank; case .credit: .credit; case .alipay, .wechat, .cash: .cash; case .investment: .investment
        }
    }
    var icon: DS.Icon {
        switch self {
        case .debit: .acctDebit; case .credit: .acctCredit; case .alipay: .acctBalance
        case .wechat: .acctWallet; case .cash: .acctCash; case .investment: .acctInvest
        }
    }
    var balanceLabel: String {
        switch self {
        case .credit: "欠款"; case .investment: "现值"; default: "余额"
        }
    }
    static func of(_ account: Account) -> AccountType {
        switch account.kind {
        case .bank: .debit
        case .credit: .credit
        case .investment: .investment
        case .cash, .receivable:
            account.name.contains("支付宝") ? .alipay : account.name.contains("微信") ? .wechat : .cash
        }
    }
    static var gridItems: [DSTypeGrid.Item] { allCases.map { DSTypeGrid.Item(id: $0.rawValue, title: $0.title, icon: $0.icon) } }
}

struct SettingsSheetHost: View {
    let sheet: SettingsSheet
    @Environment(AppStore.self) private var store

    var body: some View {
        let _ = SettingsRenderCounts.hit("sheetHost")
        switch sheet {
        case .cycle: CycleDaySheet()
        case .saving: SavingAmountSheet()
        case .onboardBalance(let id): OnboardBalanceSheet(accountID: id)
        case .appearance: AppearanceSheet()
        case .export: ExportSheet()
        case .apiKey(let enabling): APIKeySheet(enabling: enabling)
        case .weeklyTime: WeeklyTimeSheet()
        case .addCategory(let income): CategoryEditorSheet(existingName: nil, income: income)
        case let .editCategory(name, income): CategoryEditorSheet(existingName: name, income: income)
        case let .addSubcategory(category, income): TextEntrySheet(title: "添加小类", placeholder: category, initial: "", identifier: "subcategoryName") { name, ledger in
            try CategoryModel.addSubcategory(name, to: category, income: income, in: &ledger)
        }
        case let .renameSubcategory(category, sub, income): TextEntrySheet(title: "改名", placeholder: sub, initial: sub, identifier: "subcategoryName") { name, ledger in
            try CategoryModel.renameSubcategory(sub, in: category, to: name, income: income, ledger: &ledger)
        }
        case .captureCard(let card): CaptureCardSheet(card: card)
        case .captureMerchant(let key): CaptureMerchantSheet(key: key)
        case .captureAddCard: CaptureCardSheet(card: nil)
        case let .accountAdd(type, onboarding): AccountAddSheet(type: type ?? .debit, onboarding: onboarding)
        case .accountName(let id): TextEntrySheet(title: "名称", placeholder: "名称", initial: store.ledger.accounts.first { $0.id == id }?.name ?? "", identifier: "accountName",
                                                  check: { name, ledger in AccountFormCheck.nameProblem(name, excluding: id, in: ledger)?.message }) { name, ledger in
            try Accounts.update(id, .init(name: name), in: &ledger, now: Dates.now)
        }
        case .accountType(let id): AccountTypeSheet(accountID: id)
        case .accountLimit(let id): CreditLimitSheet(accountID: id)
        case let .accountDay(id, statement): AccountDaySheet(accountID: id, statement: statement)
        }
    }
}

// MARK: 出错 · 指到某一行

/// A form row that would stop the save: a 1.5 warn border, the reason 8 below it, one shake and a warning tap.
/// Reduce Motion keeps the border and drops the shake (EntryShake). `trigger` changes each time the row is marked.
struct FieldProblemRow: ViewModifier {
    let message: String?
    let radius: CGFloat
    let trigger: Int

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            content
                .overlay {
                    if message != nil {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(DS.Color.warn, lineWidth: DS.Stroke.focus).allowsHitTesting(false)
                    }
                }
                .modifier(EntryShake(trigger: trigger))
            if let message {
                HStack(spacing: DS.Space.s4) {
                    DSIconView(icon: .warning, size: SettingsSpec.problemIcon, color: DS.Color.warnInk)
                    Text(message).dsText(DS.Font.tSub).foregroundStyle(DS.Color.warnInk)
                }
                .padding(.leading, DS.Space.s12)
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func fieldProblem(_ message: String?, radius: CGFloat = DS.Radius.s, trigger: Int) -> some View {
        modifier(FieldProblemRow(message: message, radius: radius, trigger: trigger))
    }
}

// MARK: Frame

/// The batch-1 sheet: grabber, 48 pt left-aligned title, scrim tap or swipe to close.
struct SettingsSheetFrame<Content: View>: View {
    let title: String
    var identifier = "settingsSheet"
    var action: SheetHeaderAction? = nil
    @ViewBuilder var content: (_ close: @escaping () -> Void) -> Content
    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var dsReduceMotion
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled
    @State private var motion = EntrySheetMotion(settled: SettingsFixture.current != nil)

    private var reduced: Bool { !animationsEnabled || dsReduceMotion }

    var body: some View {
        OverviewSheet(title: title, motion: motion, close: finish, action: action.map { action in
            SheetHeaderAction(title: action.title, identifier: action.identifier) {
                action.run(); motion.close(reduced: reduced, sealed: true, onClose: finish)
            }
        }) {
            content { motion.close(reduced: reduced, sealed: true, onClose: finish) }
        }
        .accessibilityIdentifier(identifier)
    }

    private func finish() { store.navigation.settingsSheet = nil }
}

/// Fields above, a primary button 14 above the 280 pt digits tray.
struct KeypadSheetLayout<Fields: View>: View {
    let cta: String
    let enabled: Bool
    var identifier = "settingsSheetDone"
    let onKey: (String) -> Void
    let action: () -> Void
    @ViewBuilder var fields: () -> Fields

    var body: some View {
        VStack(spacing: .zero) {
            fields().padding(.top, DS.Space.s4)
            DSButton(cta, enabled: enabled, action: action).accessibilityIdentifier(identifier)
                .padding(.top, OverviewSpec.valuationApplyTop)
        }.padding(.horizontal, DS.Space.s20).padding(.bottom, OverviewSpec.valuationApplyTop)
        DSKeypad(onKey: onKey, variant: .digits)
            .frame(height: OverviewSpec.valuationTrayHeight, alignment: .top)
            .background(DS.Color.tray)
    }
}

/// The focused amount box: label left, 28 pt number right.
struct SettingsAmountBox<Below: View>: View {
    let label: String
    let value: String
    var focused = true
    @ViewBuilder var below: () -> Below

    var body: some View {
        VStack(spacing: .zero) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2)
                Spacer(minLength: DS.Space.s8)
                Text(value).dsText(SettingsSpec.amount).foregroundStyle(DS.Color.ink)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                    .accessibilityIdentifier("settingsAmount")
            }
            below()
        }
        .padding(.horizontal, DS.Space.s16).padding(.vertical, SettingsSpec.amountVertical)
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                .strokeBorder(focused ? DS.Color.accent : DS.Color.separator, lineWidth: focused ? DS.Stroke.focus : DS.Stroke.hairline)
        }
        .accessibilityElement(children: .combine)
    }
}

extension SettingsAmountBox where Below == EmptyView {
    init(label: String, value: String, focused: Bool = true) {
        self.init(label: label, value: value, focused: focused) { EmptyView() }
    }
}

/// A row of selectable capsule chips.
struct SettingsChips: View {
    struct Chip: Identifiable {
        let id: String
        let title: String
        let selected: Bool
    }
    let chips: [Chip]
    var outlined = false
    let select: (String) -> Void

    var body: some View {
        HStack(spacing: DS.Space.s8) {
            ForEach(chips) { chip in
                Button { select(chip.id) } label: {
                    Text(chip.title).dsText(chip.selected ? DS.Font.tSubStrong : DS.Font.tSub).monospacedDigit()
                        .foregroundStyle(chip.selected ? DS.Color.accentInk : DS.Color.ink2).lineLimit(1)
                        .padding(.horizontal, DS.Space.s12).frame(minHeight: DS.Size.chipH)
                        .background(chip.selected ? DS.Color.accentSoft : (outlined ? .clear : DS.Color.surface), in: DS.Shape.pill)
                        .overlay {
                            if outlined && !chip.selected { DS.Shape.pill.strokeBorder(DS.Color.separator, lineWidth: DS.Stroke.hairline) }
                        }
                        .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.dsPressStyle().accessibilityAddTraits(chip.selected ? .isSelected : []).accessibilityIdentifier("settingsChip_" + chip.id)
            }
            Spacer(minLength: .zero)
        }
    }
}

// MARK: 周期起始日

struct CycleDaySheet: View {
    @Environment(AppStore.self) private var store
    @State private var day = Payday.defaultDay
    @State private var shift = false
    @State private var loaded = false

    var body: some View {
        SettingsSheetFrame(title: "周期起始日", identifier: "cycleSheet") { close in
            VStack(spacing: .zero) {
                DSDayGrid(selection: day) { day = $0 }.padding(.top, DS.Space.s4)
                CyclePreview(day: day, shift: shift, now: store.ledger.financialNow).padding(.top, SettingsSpec.previewTop)
                HStack {
                    Text("遇周末提前一天").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink)
                    Spacer(minLength: DS.Space.s8)
                    DSSwitch(title: "遇周末提前一天", isOn: $shift, showsTitle: false).accessibilityIdentifier("cycleWeekendShift")
                }
                .padding(.horizontal, SettingsSpec.cardInset).frame(minHeight: SettingsSpec.row)
                .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                .padding(.top, DS.Space.s20)
                DSButton("完成") {
                    let day = day, shift = shift, now = store.ledger.financialNow
                    if store.update("周期起始日", entryMotion: false, showToast: false, { try CycleStart.set(day: day, weekendShift: shift, in: &$0, now: now) }) { close() }
                }.accessibilityIdentifier("cycleDone").padding(.top, SettingsSpec.groupGap)
            }
            .padding(.horizontal, DS.Space.s20).padding(.bottom, OverviewSpec.periodBottom)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            day = CycleStart.day(in: store.ledger.current, now: store.ledger.financialNow)
            shift = store.ledger.preferences.shiftsWeekendPayday
        }
    }
}

/// This cycle and the next as two halves, with today's marker. Only the bar moves on change.
struct CyclePreview: View {
    let day: Int
    let shift: Bool
    let now: Date
    @Environment(\.dsReduceMotion) private var dsReduceMotion
    @Environment(\.dsAnimationsEnabled) private var animationsEnabled

    var body: some View {
        let _ = SettingsRenderCounts.hit("cyclePreview")
        let current = CycleStart.cycle(day: day, weekendShift: shift, now: now)
        let next = CycleStart.nextCycle(day: day, weekendShift: shift, now: now)
        let total = Double(max(1, days(current.start, Dates.addDays(1, to: next.end))))
        let thisShare = Double(days(current.start, next.start)) / total
        let today = Double(days(current.start, Dates.day(now))) / total
        VStack(spacing: SettingsSpec.labelGap) {
            GeometryReader { geometry in
                let width = max(0, geometry.size.width - SettingsSpec.previewGap)
                ZStack(alignment: .leading) {
                    HStack(spacing: SettingsSpec.previewGap) {
                        Capsule(style: .continuous).fill(DS.Color.accent).frame(width: width * thisShare)
                        Capsule(style: .continuous).fill(DS.Color.track)
                    }.frame(height: SettingsSpec.previewBar)
                    Capsule(style: .continuous).fill(DS.Color.ink)
                        .frame(width: SettingsSpec.markerWidth, height: SettingsSpec.markerHeight)
                        .offset(x: geometry.size.width * today)
                }.frame(maxHeight: .infinity)
            }.frame(height: SettingsSpec.markerHeight)
            HStack(spacing: .zero) {
                Text("\(Text("本期").fontWeight(.semibold).foregroundStyle(DS.Color.ink)) \(SettingsDisplay.range(current.start, current.end))")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("下期 " + SettingsDisplay.range(next.start, next.end)).frame(maxWidth: .infinity, alignment: .leading)
            }
            .dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
            .accessibilityElement(children: .combine).accessibilityIdentifier("cyclePreviewRange")
        }
        .animation(animationsEnabled ? DSMotion.animation(.control, reduceMotion: dsReduceMotion) : nil, value: day)
        .animation(animationsEnabled ? DSMotion.animation(.control, reduceMotion: dsReduceMotion) : nil, value: shift)
    }

    private func days(_ from: Date, _ to: Date) -> Int {
        Dates.calendar.dateComponents([.day], from: Dates.day(from), to: Dates.day(to)).day ?? 0
    }
}

// MARK: 先攒

struct SavingAmountSheet: View {
    @Environment(AppStore.self) private var store
    @State private var keypad = EntryKeypad()
    @State private var sharing = false
    @State private var sharePercent = 20
    @State private var replace = true
    @State private var loaded = false

    var body: some View {
        let takeHome = SettingsSummary.takeHome(in: store.ledger.current, now: store.ledger.financialNow)
        let current = SettingsSummary.savingTarget(in: store.ledger.current, now: store.ledger.financialNow)
        let amount = keypad.amount ?? 0
        let estimatedShare = SavingRule.share(sharePercent).target(income: takeHome)
        let values = (SettingsSummary.savingChips(takeHome: takeHome) + [current]).reduce(into: [Int64]()) { if $1 > 0 && !$0.contains($1) { $0.append($1) } }
        let shareEnabled = (SettingsSpec.savingShareMin...SettingsSpec.savingShareMax).contains(sharePercent)
        SettingsSheetFrame(title: "每月先攒", identifier: "savingSheet") { close in
            KeypadSheetLayout(cta: "完成", enabled: sharing ? shareEnabled : keypad.amount != nil, onKey: press, action: {
                let now = store.ledger.financialNow
                if sharing {
                    let pct = sharePercent
                    if store.update("先攒", entryMotion: false, showToast: false, { $0.savingRule = .share(pct) }) { close() }
                } else {
                    let value = keypad.amount ?? 0
                    if store.update("先攒", entryMotion: false, showToast: false, {
                        try SettingsSummary.updateSavingAmount(value, preservingShareMode: false, in: &$0, now: now)
                    }) { close() }
                }
            }) {
                DSSegmented(choices: [(false, "固定金额"), (true, "按进账比例")],
                            selection: Binding(get: { sharing }, set: { next in
                                sharing = next
                                replace = true
                            }),
                            width: nil,
                            identifier: { $0 ? "savingSheetMode_share" : "savingSheetMode_fixed" })
                    .padding(.bottom, SettingsSpec.chipsTop)
                if sharing {
                    SettingsAmountBox(label: "每笔进账留出", value: "\(sharePercent)%") {
                        DSSplitBar(share: Double(sharePercent) / 100.0).padding(.top, SettingsSpec.chipsTop)
                        if takeHome > 0 {
                            HStack {
                                Text("按 " + SettingsDisplay.cny(takeHome) + " 算约 " + SettingsDisplay.cny(estimatedShare))
                                Spacer(minLength: DS.Space.s8)
                                Text("留给花 " + SettingsDisplay.cny(max(0, takeHome - estimatedShare)))
                            }.dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
                                .padding(.top, SettingsSpec.labelsTop)
                        }
                    }
                    SettingsChips(chips: SettingsSpec.savingShareChips.map {
                        .init(id: "\($0)", title: "\($0)%", selected: $0 == sharePercent)
                    }) { id in
                        sharePercent = Int(id) ?? sharePercent
                        replace = true
                    }.padding(.top, SettingsSpec.chipsTop)
                } else {
                    SettingsAmountBox(label: "每月先攒", value: text()) {
                        if takeHome > 0 {
                            DSSplitBar(share: Double(amount) / Double(takeHome)).padding(.top, SettingsSpec.chipsTop)
                            HStack {
                                Text("先攒 " + OverviewDisplay.share(amount, of: takeHome))
                                Spacer(minLength: DS.Space.s8)
                                Text("留给花 " + SettingsDisplay.cny(takeHome - amount))
                            }.dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
                                .padding(.top, SettingsSpec.labelsTop)
                        }
                    }
                    SettingsChips(chips: values.map { .init(id: "\($0)", title: SettingsDisplay.cny($0), selected: $0 == amount) }) { id in
                        keypad = EntryKeypad(amount: Int64(id) ?? 0); replace = true
                    }.padding(.top, SettingsSpec.chipsTop)
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let ledger = store.ledger.current
            if case .share(let pct) = ledger.savingRule {
                sharing = true
                sharePercent = pct
            } else {
                sharing = false
                sharePercent = ledger.lastSavingSharePercent ?? 20
            }
            keypad = EntryKeypad(amount: store.settingsFixture?.savingInput ?? current)
        }
    }

    private func text() -> String {
        SettingsDisplay.typed(replace ? SettingsDisplay.inputMoney(keypad.amount ?? 0) : keypad.groupedText)
    }

    private func press(_ key: String) {
        if sharing {
            if key == "⌫" {
                sharePercent = replace ? 0 : sharePercent / 10
                replace = false
                return
            }
            guard key.count == 1, let digit = Int(key) else { return }
            let candidate = replace ? digit : sharePercent * 10 + digit
            replace = false
            sharePercent = min(SettingsSpec.savingShareMax, candidate)
            return
        }
        if replace { keypad.reset(); replace = false }
        keypad.press(key)
    }
}

// MARK: 外观 / 导出

struct AppearanceSheet: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        SettingsSheetFrame(title: "外观", identifier: "appearanceSheet") { close in
            DSPeriodOptionGroup(options: [.init(id: "system", title: "跟随系统"), .init(id: "light", title: "浅色"), .init(id: "dark", title: "深色")],
                                selection: store.ledger.preferences.appearance, rowHeight: SettingsSpec.row, identifierPrefix: "appearance_") { value in
                if store.update("外观", entryMotion: false, showToast: false, { $0.preferences.appearance = value }) { close() }
            }
            .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s4).padding(.bottom, OverviewSpec.periodBottom)
        }
    }
}

struct ExportSheet: View {
    @Environment(AppStore.self) private var store
    @State private var range = ExportRange.current
    @State private var exporting = false

    var body: some View {
        let ledger = store.ledger.current, now = store.ledger.financialNow
        SettingsSheetFrame(title: "导出账单", identifier: "exportSheet") { close in
            VStack(spacing: .zero) {
                DSPeriodOptionGroup(options: ExportRange.allCases.map { option in
                    let interval = option.interval(in: ledger, now: now)
                    let count = "\(LedgerBackup.exportCount(ledger, in: interval).formatted()) 笔"
                    return .init(id: option.rawValue, title: title(option),
                                 range: interval.map { SettingsDisplay.range($0.lowerBound, $0.upperBound) + " · " + count } ?? count)
                }, selection: range.rawValue, rowHeight: SettingsSpec.row, identifierPrefix: "exportRange_") { range = ExportRange(rawValue: $0) ?? .current }
                DSButton("导出 CSV", enabled: !exporting) { export(close) }
                    .accessibilityIdentifier("exportCSV").padding(.top, DS.Space.s20)
            }
            .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s4).padding(.bottom, OverviewSpec.periodBottom)
        }
    }

    private func title(_ range: ExportRange) -> String {
        switch range {
        case .current: "本期"
        case .previous: "上期"
        case .all: "全部"
        }
    }

    private func export(_ close: @escaping () -> Void) {
        let ledger = store.ledger.current, interval = range.interval(in: ledger, now: store.ledger.financialNow)
        let name = "余白账目-" + Dates.text(store.ledger.financialNow) + ".csv"
        exporting = true
        Task {
            let written = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                do { try LedgerBackup.entriesCSV(ledger, in: interval).write(to: url, options: .atomic); return .success(url) } catch { return .failure(error) }
            }.value
            exporting = false
            let url: URL
            switch written {
            case .success(let file): url = file
            case .failure(let error):
                // Out of space has one place to fix it; anything else says its own reason.
                store.navigation.warning = ExportFailure.isOutOfSpace(error)
                    ? WarningBar(message: "没导出，存储空间不够", action: .storage)
                    : WarningBar(message: WarningBar.reason(error.localizedDescription))
                return
            }
            SystemShare.present(url)
            close()
        }
    }
}

enum ExportFailure {
    static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        return (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError)
            || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC))
    }
}

/// The system share sheet.
@MainActor enum SystemShare {
    static func present(_ url: URL) {
        #if os(iOS)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              var top = scene.keyWindow?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = top.view
        top.present(controller, animated: true)
        #endif
    }
}

// MARK: Text

/// One text field and 完成, for names.
struct TextEntrySheet: View {
    let title: String
    let placeholder: String
    let initial: String
    let identifier: String
    /// A reason the text cannot be saved, shown on the row (同名账户…); nil when the form has no such check.
    var check: ((String, Ledger) -> String?)? = nil
    let save: (String, inout Ledger) throws -> Void
    @Environment(AppStore.self) private var store
    @State private var text = ""
    @State private var loaded = false
    @State private var problem: String?
    @State private var pulse = 0
    @AccessibilityFocusState private var fieldFocused: Bool

    var body: some View {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        SettingsSheetFrame(title: title, identifier: identifier + "Sheet") { close in
            VStack(spacing: DS.Space.s16) {
                DSInlineTextField(title: placeholder, text: $text, onSubmit: { commit(close) }).accessibilityIdentifier(identifier)
                    .accessibilityFocused($fieldFocused)
                    .fieldProblem(problem, trigger: pulse)
                DSButton("完成", enabled: problem == nil && !clean.isEmpty && clean != initial) { commit(close) }.accessibilityIdentifier(identifier + "Done")
                    .opacity(problem == nil ? 1 : SettingsSpec.problemDimmed)
            }
            .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s4).padding(.bottom, DS.Space.s20)
        }
        .onAppear { if !loaded { loaded = true; text = initial } }
        .onChange(of: text) { _, _ in problem = nil }
    }

    private func commit(_ close: @escaping () -> Void) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != initial else { return }
        if let reason = check?(clean, store.ledger.current) {
            problem = reason; pulse &+= 1; fieldFocused = true
            #if os(iOS)
            AccessibilityNotification.Announcement(placeholder + "，" + reason).post()
            #endif
            return
        }
        if store.update(title, entryMotion: false, showToast: false, { try save(clean, &$0) }) { close() }
    }
}

/// Add or edit a category (name + 48 expense / 18 income icons) from Settings (YHU-11 #9 / 6A).
struct CategoryEditorSheet: View {
    let existingName: String?
    let income: Bool
    @Environment(AppStore.self) private var store
    @State private var text = ""
    @State private var pickedIcon: DS.Icon?
    @State private var loaded = false

    private var existing: YubaiCore.Category? {
        guard let existingName else { return nil }
        return store.ledger.current.categories.first { $0.name == existingName && $0.income == income }
    }

    private var title: String {
        if existingName != nil { return "编辑分类" }
        return income ? "添加收入分类" : "添加支出分类"
    }

    private var displayedIcon: DS.Icon {
        if let pickedIcon { return pickedIcon }
        if let existing { return existing.entryIcon }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            return DS.Icon(ledgerCategory: YubaiCore.Category(clean, income: income))
        }
        return income ? .incSalary : .catTag
    }

    private var canSave: Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        if let existingName {
            let iconChanged = pickedIcon != nil && pickedIcon != existing?.entryIcon
            return clean != existingName || iconChanged
        }
        return true
    }

    var body: some View {
        SettingsSheetFrame(title: title, identifier: "categoryNameSheet") { close in
            VStack(spacing: DS.Space.s16) {
                displayedIcon.view(size: EntrySpec.editIcon, color: DS.Color.accentInk)
                    .frame(width: EntrySpec.editCircle, height: EntrySpec.editCircle)
                    .background(DS.Color.accentSoft, in: Circle())
                    .accessibilityHidden(true)
                DSInlineTextField(title: "名称", text: $text, autoFocus: false, onSubmit: { commit(close) })
                    .accessibilityIdentifier("categoryName")
                CategoryIconGrid(income: income, selected: displayedIcon) { icon in
                    pickedIcon = icon
                }
                .padding(.vertical, DS.Space.s12)
                .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
                DSButton("完成", enabled: canSave) { commit(close) }
                    .accessibilityIdentifier("categoryNameDone")
            }
            .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s4).padding(.bottom, DS.Space.s20)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existingName { text = existingName }
        }
    }

    private func commit(_ close: @escaping () -> Void) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let income = income, existingName = existingName, picked = pickedIcon
        let ok = store.update(title, entryMotion: false, showToast: false) { ledger in
            if let old = existingName {
                if clean != old { try CategoryModel.rename(old, to: clean, income: income, in: &ledger) }
                if let picked { try CategoryModel.setIcon(picked.rawValue, category: clean, income: income, in: &ledger) }
            } else {
                var added = YubaiCore.Category(clean, income: income)
                added.icon = picked?.rawValue
                try CategoryModel.add(added, in: &ledger)
            }
        }
        if ok { close() }
    }
}

// MARK: AI

struct APIKeySheet: View {
    let enabling: Bool
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.dsReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var key = ""
    @State private var replacing = false
    @State private var saving = false
    @State private var testing = false
    @State private var verifyError: DeepSeekKeyCheckResult?
    @State private var loaded = false
    @State private var confirmingDelete = false
    @State private var closeRequested = false
    @State private var successHaptic = 0
    @State private var warningHaptic = 0
    @State private var verifyTask: Task<Void, Never>?

    /// A key is already saved in the keychain (1A: show current-key card first).
    private var hasKey: Bool { store.settingsFixture.map(\.hasSavedKey) ?? IntelligenceRuntime.cloud.hasKeychainKey }

    private var savedKeyValue: String? {
        if let fixture = store.settingsFixture { return fixture.hasSavedKey ? fixture.apiKey : nil }
        return IntelligenceRuntime.cloud.hasKeychainKey ? IntelligenceRuntime.cloud.configuration?.apiKey : nil
    }

    private var effectiveHealth: CloudKeyHealth {
        if store.settingsFixture != nil { return .connected }
        return IntelligenceRuntime.cloud.keyHealth
    }

    private var valid: Bool {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.hasPrefix("sk-") && clean.count > SettingsSpec.keyPrefix + SettingsSpec.keySuffix
    }

    var body: some View {
        SettingsSheetFrame(title: "DeepSeek 密钥", identifier: "apiKeySheet") { close in
            VStack(spacing: .zero) {
                if hasKey && !replacing {
                    savedKeySection
                } else {
                    inputSection(close: close)
                }
            }
            .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s4).padding(.bottom, OverviewSpec.periodBottom)
            .onChange(of: closeRequested) { _, requested in if requested { close() } }
            .onChange(of: key) { _, _ in if verifyError != nil { verifyError = nil } }
        }
        .overlay {
            if confirmingDelete {
                SettingsConfirm(consequence: "删除后云端 AI 关闭。", action: "删除", cancel: { confirmingDelete = false }, confirm: deleteKey)
            }
        }
        .sensoryFeedback(DSMotion.Haptic.save, trigger: successHaptic)
        .sensoryFeedback(DSMotion.Haptic.overspend, trigger: warningHaptic)
        .sensoryFeedback(DSMotion.Haptic.toggle, trigger: replacing)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let fixture = store.settingsFixture, !fixture.hasSavedKey {
                key = fixture.apiKey ?? ""
            }
            confirmingDelete = store.settingsFixture == .aiKeyDelete
        }
        .onDisappear { verifyTask?.cancel(); verifyTask = nil }
    }

    // MARK: 1A + 2A 已有密钥态

    private var savedKeySection: some View {
        VStack(spacing: .zero) {
            VStack(spacing: .zero) {
                Group {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: DS.Space.s8) {
                            Text(savedMasked).dsText(SettingsSpec.key).foregroundStyle(DS.Color.ink).lineLimit(1)
                            statusPill
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        HStack(spacing: DS.Space.s8) {
                            Text(savedMasked).dsText(SettingsSpec.key).foregroundStyle(DS.Color.ink).lineLimit(1)
                            Spacer(minLength: DS.Space.s8)
                            statusPill
                        }
                    }
                }
                .padding(.horizontal, SettingsSpec.cardInset).padding(.vertical, SettingsSpec.keyCardPaddingV)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(savedKeyAccessibilityLabel)
                .accessibilityIdentifier("apiKeyCard")

                Button { testSavedKey() } label: {
                    HStack(spacing: DS.Space.s8) {
                        Text("测试连接").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink)
                        Spacer(minLength: DS.Space.s8)
                        if testing {
                            APIKeyBreathingDots(color: DS.Color.accentInk)
                                .accessibilityLabel("连接测试中")
                        } else {
                            DSIconView(icon: .refresh, size: SettingsSpec.keyActionIcon, color: DS.Color.ink3)
                        }
                    }
                    .padding(.horizontal, SettingsSpec.cardInset)
                    .frame(minHeight: SettingsSpec.keyActionRow)
                    .overlay(alignment: .top) { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                    .contentShape(Rectangle())
                }
                .dsPressStyle().disabled(testing)
                .accessibilityIdentifier("apiKeyTest")
            }
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))

            DSButton("更换密钥", kind: .secondary, enabled: !testing) {
                withAnimation(DSMotion.animation(.accordion, reduceMotion: reduceMotion)) {
                    key = ""; verifyError = nil; replacing = true
                }
            }
            .padding(.top, SettingsSpec.keyButtonsTop)
            .accessibilityIdentifier("apiKeyReplace")

            Button { confirmingDelete = true } label: {
                Text("删除密钥").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.warnStrong)
                    .frame(maxWidth: .infinity, minHeight: SettingsSpec.keyDangerCard)
                    .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
                    .contentShape(Rectangle())
            }
            .dsPressStyle().disabled(testing)
            .padding(.top, DS.Space.s12)
            .accessibilityIdentifier("apiKeyDelete")
        }
    }

    private var statusPill: some View {
        let health = effectiveHealth
        let foreground: Color = health == .connected ? DS.Color.accentInk : (health.isWarning ? DS.Color.warnInk : DS.Color.ink3)
        let background: Color = health == .connected ? DS.Color.accentSoft : (health.isWarning ? DS.Color.warnSoft : DS.Color.surface)
        return HStack(spacing: DS.Space.s4) {
            if health == .connected {
                DSIconView(icon: .done, size: SettingsSpec.keyStatusIcon, color: foreground)
            } else if health.isWarning {
                DSIconView(icon: .warning, size: SettingsSpec.keyStatusIcon, color: foreground)
            }
            Text(health.pillTitle).dsText(DS.Font.tCaption).foregroundStyle(foreground)
        }
        .padding(.horizontal, SettingsSpec.keyStatusPillInset)
        .frame(height: SettingsSpec.keyStatusPillHeight)
        .dsPill(background)
        .fixedSize()
        .accessibilityIdentifier("apiKeyStatus")
    }

    // MARK: 未填态 / 更换态（3A 保存前验证）

    private func inputSection(close: @escaping () -> Void) -> some View {
        VStack(spacing: .zero) {
            if replacing {
                HStack(spacing: DS.Space.s8) {
                    Text("当前密钥").dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                    Spacer(minLength: DS.Space.s8)
                    Text(savedShort).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
                }
                .padding(.horizontal, DS.Space.s4).padding(.bottom, SettingsSpec.keyHeaderGap)
            }

            HStack(spacing: DS.Space.s8) {
                DSInlineTextField(title: "sk-", text: $key, autoFocus: false, secure: false, embedded: true, font: SettingsSpec.key) {
                    save(close)
                }
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .disabled(saving)
                .accessibilityIdentifier("apiKeyField")

                if !key.isEmpty && !saving {
                    Button { key = ""; verifyError = nil } label: {
                        DSIconView(icon: .clear, size: SettingsSpec.keyActionIcon, color: DS.Color.ink3)
                            .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin).contentShape(Rectangle())
                    }
                    .dsPressStyle().accessibilityLabel("清空").accessibilityIdentifier("apiKeyClear")
                }
            }
            .padding(.leading, SettingsSpec.cardInset)
            .padding(.trailing, key.isEmpty || saving ? SettingsSpec.cardInset : SettingsSpec.keyInputTrailing)
            .frame(minHeight: SettingsSpec.row)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                    .strokeBorder(verifyError != nil ? DS.Color.warn : DS.Color.accent, lineWidth: DS.Stroke.focus)
            }

            if let verifyError {
                HStack(spacing: DS.Space.s8) {
                    HStack(spacing: DS.Space.s8) {
                        DSIconView(icon: .warning, size: SettingsSpec.keyFeedbackIcon, color: DS.Color.warnInk)
                        Text(feedbackText(for: verifyError)).dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.warnInk)
                    }.dsFillWidth()
                    if verifyError == .network {
                        Button { forceSave(close) } label: {
                            Text("仍然保存").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.warnStrong)
                                .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                        }.dsPressStyle().fixedSize().accessibilityIdentifier("apiKeyForceSave")
                    }
                }
                .padding(.horizontal, DS.Space.s12).padding(.vertical, SettingsSpec.keyFeedbackVertical)
                .background(DS.Color.warnSoft, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                .padding(.top, DS.Space.s12)
                .accessibilityIdentifier("apiKeyFeedback")
            }

            if typeSize.isAccessibilitySize {
                VStack(spacing: DS.Space.s8) {
                    DSButton("粘贴", kind: .secondary, enabled: !saving) { pasteKey() }.accessibilityIdentifier("apiKeyPaste")
                    saveButton(close: close)
                }.padding(.top, SettingsSpec.keyButtonsTop)
            } else {
                GeometryReader { geometry in
                    let paste = max(0, geometry.size.width - DS.Space.s12) * SettingsSpec.pasteShare
                    HStack(spacing: DS.Space.s12) {
                        DSButton("粘贴", kind: .secondary, enabled: !saving) { pasteKey() }.frame(width: paste).accessibilityIdentifier("apiKeyPaste")
                        saveButton(close: close)
                    }
                }.frame(height: DS.Size.buttonH).padding(.top, SettingsSpec.keyButtonsTop)
            }

            if replacing {
                Button {
                    withAnimation(DSMotion.animation(.accordion, reduceMotion: reduceMotion)) {
                        key = ""; verifyError = nil; replacing = false
                    }
                } label: {
                    Text("取消").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.ink3)
                        .frame(maxWidth: .infinity, minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.dsPressStyle().disabled(saving).accessibilityIdentifier("apiKeyCancelReplace").padding(.top, DS.Space.s8)
            } else {
                Button {
                    if let url = URL(string: "https://platform.deepseek.com/api_keys") { openURL(url) }
                } label: {
                    HStack(spacing: DS.Space.s4) {
                        Text("去 DeepSeek 申请").dsText(DS.Font.tLabelStrong)
                        DSIconView(icon: .arrowOut, size: SettingsSpec.linkIcon, color: DS.Color.accentInk)
                    }.foregroundStyle(DS.Color.accentInk).frame(maxWidth: .infinity, minHeight: DS.Size.tapMin).contentShape(Rectangle())
                }.dsPressStyle().disabled(saving).accessibilityIdentifier("apiKeyApply").padding(.top, DS.Space.s8)
            }
        }
    }

    @ViewBuilder
    private func saveButton(close: @escaping () -> Void) -> some View {
        if saving {
            APIKeyBreathingDots(color: DS.Color.onAccent)
                .frame(maxWidth: .infinity, minHeight: DS.Size.buttonH)
                .dsPill(DS.Color.accent)
                .accessibilityLabel("验证连接中")
                .accessibilityIdentifier("apiKeySave")
        } else {
            DSButton("保存", enabled: valid) { save(close) }.accessibilityIdentifier("apiKeySave")
        }
    }

    // MARK: Formatting & Actions

    private var savedMasked: String {
        guard let clean = savedKeyValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              clean.count > SettingsSpec.keyPrefix + SettingsSpec.keySuffix else { return "sk-" }
        return String(clean.prefix(SettingsSpec.keyPrefix))
            + String(repeating: "•", count: SettingsSpec.keyMaskBullets)
            + String(clean.suffix(SettingsSpec.keySuffix))
    }

    private var savedShort: String {
        guard let clean = savedKeyValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              clean.count > SettingsSpec.keyPrefix + SettingsSpec.keySuffix else { return "未填" }
        return String(clean.prefix(SettingsSpec.keyPrefix)) + "…" + String(clean.suffix(SettingsSpec.keySuffix))
    }

    private var savedKeyAccessibilityLabel: String {
        let suffix = savedKeyValue.map { String($0.suffix(SettingsSpec.keySuffix)).map(String.init).joined(separator: " ") } ?? ""
        return "已保存 DeepSeek 密钥，尾号 \(suffix)，\(effectiveHealth.pillTitle)"
    }

    private func feedbackText(for result: DeepSeekKeyCheckResult) -> String {
        switch result {
        case .unauthorized: return "密钥无效"
        case .insufficientBalance: return "账号余额不足"
        case .network: return "连不上 DeepSeek"
        case .serverError, .invalidResponse: return "验证失败"
        case .connected: return ""
        }
    }

    private func testSavedKey() {
        guard !testing else { return }
        if store.settingsFixture != nil {
            successHaptic += 1
            store.navigation.toast = "连接正常"
            return
        }
        guard let config = IntelligenceRuntime.cloud.configuration else { return }
        testing = true
        verifyTask?.cancel()
        verifyTask = Task {
            defer { testing = false }
            let result = await DeepSeekClient(configuration: config).verifyKey()
            guard !Task.isCancelled else { return }
            IntelligenceRuntime.cloud.recordKeyCheck(result)
            if case .connected = result {
                store.ask.clearFailure()
                successHaptic += 1
                store.navigation.toast = "连接正常"
            } else {
                warningHaptic += 1
                store.navigation.toast = feedbackText(for: result)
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
            key = ""; replacing = false; verifyError = nil
            store.ask.clearFailure()
            store.update("云端 AI", entryMotion: false, showToast: false) { $0.preferences.cloudAIEnabled = false }
            closeRequested = true
        }
    }

    private func pasteKey() {
        #if os(iOS)
        if let text = UIPasteboard.general.string {
            key = text.trimmingCharacters(in: .whitespacesAndNewlines)
            verifyError = nil
        }
        #endif
    }

    private func save(_ close: @escaping () -> Void) {
        guard valid, !saving else { return }
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if store.settingsFixture != nil {
            commitSave(value, health: .connected, toast: "已连上 DeepSeek", close: close)
            return
        }
        saving = true; verifyError = nil
        verifyTask?.cancel()
        verifyTask = Task {
            let result = await DeepSeekClient(configuration: DeepSeekConfiguration(apiKey: value)).verifyKey()
            guard !Task.isCancelled else { saving = false; return }
            if case .connected = result {
                await persistAndFinish(value, health: .connected, toast: "已连上 DeepSeek", close: close)
            } else {
                saving = false
                withAnimation(DSMotion.animation(.accordion, reduceMotion: reduceMotion)) { verifyError = result }
                warningHaptic += 1
            }
        }
    }

    private func forceSave(_ close: @escaping () -> Void) {
        guard valid, !saving else { return }
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        saving = true
        Task {
            await persistAndFinish(value, health: .unverified, toast: "已离线保存", close: close)
        }
    }

    private func commitSave(_ value: String, health: CloudKeyHealth, toast: String, close: @escaping () -> Void) {
        key = ""; replacing = false; verifyError = nil
        store.ask.clearFailure()
        if enabling || !store.ledger.preferences.cloudAIEnabled {
            store.update("云端 AI", entryMotion: false, showToast: false) { $0.preferences.cloudAIEnabled = true }
        }
        successHaptic += 1
        store.navigation.toast = toast
        close()
    }

    private func persistAndFinish(_ value: String, health: CloudKeyHealth, toast: String, close: @escaping () -> Void) async {
        defer { saving = false }
        do { try await Task.detached(priority: .userInitiated) { try APIKeyStore.shared.save(value) }.value }
        catch { store.navigation.error = error.localizedDescription; return }
        IntelligenceRuntime.cloud.clearUnavailable()
        IntelligenceRuntime.cloud.refresh(); await IntelligenceRuntime.cloud.waitForRefresh()
        IntelligenceRuntime.cloud.setKeyHealth(health)
        commitSave(value, health: health, toast: toast, close: close)
    }
}

private struct APIKeyBreathingDots: View {
    let color: Color
    var body: some View {
        HStack(spacing: SettingsSpec.keyDotGap) {
            Circle().fill(color).frame(width: SettingsSpec.keyDotSize, height: SettingsSpec.keyDotSize)
            Circle().fill(color).frame(width: SettingsSpec.keyDotSize, height: SettingsSpec.keyDotSize)
            Circle().fill(color).frame(width: SettingsSpec.keyDotSize, height: SettingsSpec.keyDotSize)
        }.dsBreathe()
    }
}

struct WeeklyTimeSheet: View {
    @Environment(AppStore.self) private var store
    @State private var time = WeeklyReviewTime.standard
    @State private var loaded = false
    private static let days = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        SettingsSheetFrame(title: "每周回顾", identifier: "weeklyTimeSheet") { close in
            VStack(spacing: .zero) {
                HStack(spacing: DS.Space.s4) {
                    ForEach(Array(Self.days.enumerated()), id: \.offset) { index, name in
                        let on = time.weekday == index + 1
                        Button { time.weekday = index + 1 } label: {
                            Text(name).dsText(on ? DS.Font.tSubStrong : DS.Font.tSub)
                                .foregroundStyle(on ? DS.Color.accentInk : DS.Color.ink2)
                                .frame(maxWidth: .infinity, minHeight: DS.Size.chipH)
                                .background(on ? DS.Color.accentSoft : DS.Color.surface, in: DS.Shape.pill)
                                .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                        }.dsPressStyle().accessibilityLabel("周" + name).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                HStack(spacing: DS.Space.s12) {
                    stepper(value: $time.hour, range: 0...23, label: "时")
                    Text(":").dsText(SettingsSpec.amount).foregroundStyle(DS.Color.ink3)
                    stepper(value: $time.minute, range: 0...59, step: 5, label: "分")
                }.padding(.top, DS.Space.s20)
                DSButton("完成") {
                    let value = time
                    if store.update("每周回顾", entryMotion: false, showToast: false, { $0.preferences.weeklyReviewTime = value == .standard ? nil : value }) { close() }
                }.accessibilityIdentifier("weeklyTimeDone").padding(.top, SettingsSpec.groupGap)
            }
            .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s4).padding(.bottom, OverviewSpec.periodBottom)
        }
        .onAppear { if !loaded { loaded = true; time = store.ledger.preferences.reviewTime } }
    }

    private func stepper(value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1, label: String) -> some View {
        HStack(spacing: DS.Space.s8) {
            arrow(.back, label: "减少" + label) { value.wrappedValue = value.wrappedValue - step < range.lowerBound ? range.upperBound - range.upperBound % step : value.wrappedValue - step }
            Text(String(format: "%02d", value.wrappedValue)).dsText(SettingsSpec.amount).foregroundStyle(DS.Color.ink)
                .contentTransition(.numericText(value: Double(value.wrappedValue)))
            arrow(.chevron, label: "增加" + label) { value.wrappedValue = value.wrappedValue + step > range.upperBound ? range.lowerBound : value.wrappedValue + step }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(value.wrappedValue) " + label)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value.wrappedValue = min(range.upperBound, value.wrappedValue + step)
            case .decrement: value.wrappedValue = max(range.lowerBound, value.wrappedValue - step)
            @unknown default: break
            }
        }
    }

    private func arrow(_ icon: DS.Icon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            DSIconView(icon: icon, size: SettingsSpec.calendarArrow, color: DS.Color.ink3)
                .frame(width: DS.Size.tapMin, height: DS.Size.tapMin).contentShape(Rectangle())
        }.dsPressStyle().accessibilityLabel(label)
    }
}

// MARK: Accounts

struct AccountAddSheet: View {
    let onboarding: Bool
    @Environment(AppStore.self) private var store
    @State private var type: AccountType
    @State private var name: String
    @State private var keypad = EntryKeypad()
    @State private var replace = false
    @State private var loaded = false
    @FocusState private var nameFocused: Bool
    @State private var problem: AccountFormCheck.Problem?
    @State private var pulse = 0
    @AccessibilityFocusState private var problemFocus: AccountFormCheck.Field?

    init(type: AccountType, onboarding: Bool) {
        self.onboarding = onboarding
        _type = State(initialValue: type)
        _name = State(initialValue: type.defaultName)
    }

    var body: some View {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        SettingsSheetFrame(title: "添加账户", identifier: "accountAddSheet") { close in
            VStack(spacing: .zero) {
                VStack(spacing: .zero) {
                    DSTypeGrid(items: AccountType.gridItems, selection: type.rawValue) { id in
                        guard let next = AccountType(rawValue: id) else { return }
                        if name.isEmpty || AccountType.allCases.contains(where: { $0.defaultName == name }) { name = next.defaultName }
                        type = next
                    }
                    DSInlineTextField(title: "名称", text: $name, autoFocus: false, embedded: true)
                        .focused($nameFocused)
                        .accessibilityIdentifier("accountName")
                        .accessibilityFocused($problemFocus, equals: .name)
                        .padding(.horizontal, SettingsSpec.cardInset).frame(minHeight: SettingsSpec.nameField)
                        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                                .strokeBorder(nameFocused ? DS.Color.accent : DS.Color.separator, lineWidth: nameFocused ? DS.Stroke.focus : DS.Stroke.hairline)
                        }
                        .fieldProblem(problem?.field == .name ? problem?.message : nil, trigger: problem?.field == .name ? pulse : 0)
                        .padding(.top, SettingsSpec.chipsTop)
                    VStack(alignment: .leading, spacing: OverviewSpec.headingGap) {
                        Text(type.balanceLabel).dsText(DS.Font.tCaption).foregroundStyle(DS.Color.ink3)
                        Text(SettingsDisplay.typed(replace ? SettingsDisplay.inputMoney(keypad.amount ?? 0) : keypad.groupedText))
                            .dsText(DS.Font.nSpineLg).foregroundStyle(DS.Color.ink).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                            .accessibilityIdentifier("accountBalance")
                    }
                    .padding(.horizontal, SettingsSpec.cardInset).padding(.vertical, SettingsSpec.balanceTop)
                    .frame(maxWidth: .infinity, minHeight: SettingsSpec.balanceBox, alignment: .leading)
                    .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.s, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                            .strokeBorder(nameFocused ? DS.Color.separator : DS.Color.accent, lineWidth: nameFocused ? DS.Stroke.hairline : DS.Stroke.focus)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { nameFocused = false }
                    .accessibilityElement(children: .combine)
                    .accessibilityFocused($problemFocus, equals: .balance)
                    .fieldProblem(problem?.field == .balance ? problem?.message : nil, trigger: problem?.field == .balance ? pulse : 0)
                    .padding(.top, SettingsSpec.balanceTop)
                }.padding(.top, DS.Space.s4)
                DSButton("添加", enabled: problem == nil && !clean.isEmpty) { save(close) }.accessibilityIdentifier("saveAccount")
                    .opacity(problem == nil ? 1 : SettingsSpec.problemDimmed)
                    .padding(.top, OverviewSpec.valuationApplyTop)
            }.padding(.horizontal, DS.Space.s20).padding(.bottom, OverviewSpec.valuationApplyTop)
            if !nameFocused {
                DSKeypad(onKey: press, variant: .digits)
                    .frame(height: OverviewSpec.valuationTrayHeight, alignment: .top)
                    .background(DS.Color.tray)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if onboarding, let draft = store.navigation.onboarding.accounts.first(where: { $0.type == type }) {
                name = draft.name; keypad = EntryKeypad(amount: draft.amount ?? 0); replace = true
            }
            if let fixture = store.settingsFixture?.accountAdd { name = fixture.name; keypad = EntryKeypad(amount: fixture.amount); replace = true }
        }
        // Changing the marked row clears it at once; leaving the name row checks it.
        .onChange(of: name) { _, _ in if problem?.field == .name { problem = nil } }
        .onChange(of: keypad) { _, _ in if problem?.field == .balance { problem = nil } }
        .onChange(of: nameFocused) { _, focused in
            guard !focused, problem == nil, let found = nameProblem(name) else { return }
            mark(found)
        }
    }

    private func press(_ key: String) {
        if replace { keypad.reset(); replace = false }
        keypad.press(key)
    }

    /// 首次打开 checks against the other cards (picked or not; this card's own when editing it), the rest against the ledger.
    private func nameProblem(_ name: String) -> AccountFormCheck.Problem? {
        onboarding ? AccountFormCheck.nameProblem(name, among: store.navigation.onboarding.names(except: store.navigation.onboarding.editing))
                   : AccountFormCheck.nameProblem(name, in: store.ledger.current)
    }

    /// Marks the topmost problem row: border, reason, one shake, VoiceOver lands on it.
    private func mark(_ found: AccountFormCheck.Problem) {
        problem = found; pulse &+= 1; problemFocus = found.field
        #if os(iOS)
        AccessibilityNotification.Announcement((found.field == .name ? "名称，" : type.balanceLabel + "，") + found.message).post()
        #endif
    }

    private func save(_ close: @escaping () -> Void) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines), amount = keypad.amount ?? 0
        guard !clean.isEmpty else { return }
        if let found = nameProblem(clean) ?? AccountFormCheck.balanceProblem(amount) { mark(found); return }
        if onboarding {
            store.navigation.onboarding.upsert(OnboardingAccount(type: type, name: clean, amount: amount, selected: true))
            close(); return
        }
        let draft = Accounts.Draft(name: clean, kind: type.kind, balance: type == .credit ? -amount : amount)
        if store.update("添加账户", entryMotion: false, { try Accounts.add(draft, in: &$0, now: store.ledger.financialNow) }) { close() }
    }
}

struct AccountTypeSheet: View {
    let accountID: UUID
    @Environment(AppStore.self) private var store
    @State private var type: AccountType = .debit
    @State private var loaded = false

    var body: some View {
        SettingsSheetFrame(title: "类型", identifier: "accountTypeSheet") { close in
            VStack(spacing: .zero) {
                DSTypeGrid(items: AccountType.gridItems, selection: type.rawValue) { type = AccountType(rawValue: $0) ?? type }
                DSButton("完成") {
                    let kind = type.kind
                    if store.update("账户类型", entryMotion: false, showToast: false, { try Accounts.update(accountID, .init(kind: kind), in: &$0, now: store.ledger.financialNow) }) { close() }
                }.accessibilityIdentifier("accountTypeDone").padding(.top, DS.Space.s20)
            }
            .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s4).padding(.bottom, OverviewSpec.periodBottom)
        }
        .onAppear { if !loaded, let account = store.ledger.accounts.first(where: { $0.id == accountID }) { loaded = true; type = .of(account) } }
    }
}

struct CreditLimitSheet: View {
    let accountID: UUID
    @Environment(AppStore.self) private var store
    @State private var keypad = EntryKeypad()
    @State private var replace = true
    @State private var loaded = false

    var body: some View {
        SettingsSheetFrame(title: "额度", identifier: "creditLimitSheet") { close in
            KeypadSheetLayout(cta: "完成", enabled: keypad.amount != nil, onKey: press, action: {
                let value = keypad.amount ?? 0
                if store.update("额度", entryMotion: false, showToast: false, { try Accounts.update(accountID, .init(creditLimit: value), in: &$0, now: store.ledger.financialNow) }) { close() }
            }) {
                SettingsAmountBox(label: "额度", value: SettingsDisplay.typed(replace ? SettingsDisplay.inputMoney(keypad.amount ?? 0) : keypad.groupedText))
            }
        }
        .onAppear { if !loaded { loaded = true; keypad = EntryKeypad(amount: store.ledger.accounts.first { $0.id == accountID }?.creditLimit ?? 0) } }
    }

    private func press(_ key: String) {
        if replace { keypad.reset(); replace = false }
        keypad.press(key)
    }
}

struct AccountDaySheet: View {
    let accountID: UUID
    let statement: Bool
    @Environment(AppStore.self) private var store
    @State private var day: Int?
    @State private var loaded = false

    var body: some View {
        SettingsSheetFrame(title: statement ? "账单日" : "还款日", identifier: "accountDaySheet") { close in
            VStack(spacing: .zero) {
                DSDayGrid(selection: day, identifier: "accountDay_") { day = $0 }
                DSButton("完成", enabled: day != nil) {
                    let value = day
                    let change = statement ? Accounts.Change(statementDay: .some(value)) : Accounts.Change(paymentDay: .some(value))
                    if store.update(statement ? "账单日" : "还款日", entryMotion: false, showToast: false, { try Accounts.update(accountID, change, in: &$0, now: store.ledger.financialNow) }) { close() }
                }.accessibilityIdentifier("accountDayDone").padding(.top, SettingsSpec.groupGap)
            }
            .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s4).padding(.bottom, OverviewSpec.periodBottom)
        }
        .onAppear {
            guard !loaded, let account = store.ledger.accounts.first(where: { $0.id == accountID }) else { return }
            loaded = true
            day = statement ? account.creditStatementDay : account.creditPaymentDay
        }
    }
}
