import SwiftUI
import PhotosUI
import AVFoundation
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

/// 拍小票: with a photo already in hand (a screenshot, the entry sheet's 认截图) or to take one.
struct ReceiptRequest: Equatable, Identifiable {
    let id = UUID()
    var imageData: Data?
    /// Written already: only the close spring is left, so a lock drops the request instead of keeping it.
    var saved = false
    /// The page holds changes a replacement would lose (`AppStore.requestCaptureSheet` asks first).
    var dirty = false
    /// 不保存 was accepted: only the close spring is left, so like `saved` it holds nothing a shortcut would lose.
    var leaving = false
}

private struct ReceiptLine: Identifiable {
    let id: Int
    let draft: ReceiptTextParser.Draft
    let hint: CategoryAssignment?
}

/// What went wrong, by what fixes it: the photo's problems are fixed by 重拍, the request's by 再试一次
/// with the same photo, the AI settings' (a key the service refuses, a model it does not have) by 去设置.
enum ReceiptFailure: Error, Equatable {
    case photo(String), request(String), setup(String)

    var reason: String { switch self { case .photo(let text), .request(let text), .setup(let text): text } }
}

/// The camera (or the photo library) comes up full screen first; the sheet is revealed once there is a photo.
struct ReceiptCaptureFlow: View {
    let store: AppStore
    let request: ReceiptRequest
    let close: () -> Void
    @State private var photo: Data?
    @State private var capturing: Bool
    /// Asking for camera access first: the answer picks camera or library within this same attempt.
    @State private var resolving: Bool
    /// The presentation a picked photo belongs to. The lock replaces it, so a camera or library answer that
    /// arrives afterwards (the library loads its photo asynchronously) is dropped.
    @State private var source = UUID()

    init(store: AppStore, request: ReceiptRequest, close: @escaping () -> Void) {
        self.store = store
        self.request = request
        self.close = close
        let photo = request.imageData ?? RedrawFixture.current?.receiptPhoto
        _photo = State(initialValue: photo)
        // Without AI there is nothing to read a photo with: the sheet says so straight away.
        let fixture = RedrawFixture.current
        let wantsSource = fixture == .receiptCamera
            || (photo == nil && fixture?.isReceipt != true && ReceiptCapturePage.unavailableReason(store) == nil)
        let asks = wantsSource && fixture == nil && ReceiptPhotoAccess.undetermined
        _capturing = State(initialValue: wantsSource && !asks)
        _resolving = State(initialValue: asks)
    }

    var body: some View {
        ZStack {
            if photo != nil || (!capturing && !resolving) {
                ReceiptCapturePage(store: store, requestID: request.id, photo: photo, retake: openSource, close: close)
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $capturing) {
            let token = source
            ReceiptPhotoSource { picked in
                guard token == source, !store.ledger.locked else { return }
                capturing = false
                if let picked { photo = picked } else if photo == nil { close() }
            }
            .ignoresSafeArea()
        }
        #endif
        .task { if resolving { await openAfterAsking() } }
        // The camera is presented above everything, the lock included: it goes, and with no photo yet so does the flow.
        .onChange(of: store.ledger.locked) { _, locked in
            guard locked else { return }
            source = UUID()
            guard capturing || resolving else { return }
            capturing = false; resolving = false
            if photo == nil { close() }
        }
    }

    private func openSource() {
        if ReceiptPhotoAccess.undetermined { resolving = true; Task { await openAfterAsking() } }
        else { source = UUID(); capturing = true }
    }

    private func openAfterAsking() async {
        await ReceiptPhotoAccess.ask()
        guard resolving else { return }
        resolving = false
        if store.ledger.locked { if photo == nil { close() }; return }
        source = UUID(); capturing = true
    }
}

/// canvas C1-Receipt…: the total of the checked rows leads, the account is a pill, the primary says how many.
struct ReceiptCapturePage: View {
    let store: AppStore
    /// This flow's request: `navigation.receipt` at the root, `navigation.importReceipt` over 导入.
    let requestID: UUID
    let photo: Data?
    let retake: () -> Void
    let close: () -> Void
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var motion: EntrySheetMotion
    @State private var lines: [ReceiptLine] = []
    @State private var selected = Set<Int>()
    @State private var choices: [Int: CategoryAssignment] = [:]
    @State private var shop = ""
    /// The shop's guessed category for a merged entry, by the direction of the rows merged.
    @State private var shopHints: [Nature: CategoryAssignment] = [:]
    /// The photo `lines` were read from: a retake that fails leaves both as they were.
    @State private var draftPhoto: Data?
    @State private var mode = ReceiptEntryMode.separate
    @State private var accountID: UUID?
    @State private var prepared: [EntryDraft] = []
    @State private var preparedKey: String?
    @State private var preparationID = UUID()
    @State private var recognitionID = UUID()
    @State private var availableAfter: Int64?
    @State private var reading = false
    @State private var preparing = false
    @State private var failure: ReceiptFailure?
    @State private var request: Task<Void, Never>?
    @State private var categoryPicker: EntrySheetViewModel?
    @State private var pickingAccount = false
    @State private var confirmingDiscard = false
    /// The shortcut the confirm is answering (nil: the person's own close or 去设置). Its buttons act on this one only.
    @State private var askingFor: UUID?
    @State private var confirmingRetake = false
    /// 去设置 asked to discard first: once discarded, the settings open.
    @State private var settingsAfterDiscard = false
    /// Set once the save went through: a second tap during the close spring writes nothing.
    @State private var saved = false
    /// A read the lock cancelled: it starts again on unlock.
    @State private var readInterrupted = false
    /// Bumped when a prepared draft's time arrives: what saving counts changes then, so the preview is worked out again.
    @State private var previewClock = 0
    /// The account the page opened on: picking another one is a change too. Kept in state, so a rebuild after the
    /// default account changed does not make an account-only edit look clean.
    @State private var initialAccountID: UUID?
    private let fixture = RedrawFixture.current

    init(store: AppStore, requestID: UUID, photo: Data?, retake: @escaping () -> Void, close: @escaping () -> Void) {
        self.store = store
        self.requestID = requestID
        self.photo = photo
        self.retake = retake
        self.close = close
        _motion = State(initialValue: EntrySheetMotion(settled: RedrawFixture.current.map { !$0.revealsLive } ?? false, reveals: true))
        let account = ManualBookkeeping.defaultAccount(in: store.ledger.current)?.id
        _accountID = State(initialValue: account)
        _initialAccountID = State(initialValue: account)
        if let seed = RedrawFixture.current?.receiptSeed {
            _shop = State(initialValue: seed.shop)
            _lines = State(initialValue: seed.lines.enumerated().map {
                ReceiptLine(id: $0.offset, draft: $0.element.draft, hint: .init(category: $0.element.category))
            })
            _selected = State(initialValue: seed.selected)
            _mode = State(initialValue: seed.mode)
            _shopHints = State(initialValue: [.expense: .init(category: seed.shopCategory)])
            _draftPhoto = State(initialValue: seed.lines.isEmpty ? nil : photo)
            _reading = State(initialValue: seed.reading)
            _failure = State(initialValue: seed.failure)
        }
    }

    /// 还没设 AI 密钥 / 模型用不了 / 云端智能关着, each with 去设置; nil when the receipt can be read.
    static func unavailableReason(_ store: AppStore) -> String? {
        if let fixture = RedrawFixture.current, fixture.isReceipt { return fixture == .receiptNoAI ? "还没设 AI 密钥" : nil }
        if !IntelligenceRuntime.isConfigured { return "还没设 AI 密钥" }
        if IntelligenceRuntime.cloud.unavailableModel != nil { return "模型用不了" }
        if !store.ledger.preferences.isAIEnabled(for: .receiptRecognition) { return "云端智能关着" }
        return nil
    }

    private var unavailable: String? { ReceiptCapturePage.unavailableReason(store) }
    private var accounts: [Account] { store.ledger.current.visibleAccounts.filter { !$0.archived } }
    private var account: Account? { accounts.first { $0.id == accountID } }
    private var checked: [ReceiptLine] { lines.filter { selected.contains($0.id) } }
    /// Expenses less income, without a sign.
    private var total: Int64 {
        abs(checked.reduce(Int64(0)) { $0 + ($1.draft.nature.inflow ? -$1.draft.amount : $1.draft.amount) })
    }
    /// ReceiptEntries: one entry only for checked rows of one day and one direction.
    private var canMerge: Bool {
        guard let first = checked.first else { return false }
        return checked.allSatisfy { $0.draft.nature == first.draft.nature && Dates.day($0.draft.date) == Dates.day(first.draft.date) }
    }
    private var count: Int { mode == .merged ? min(1, checked.count) : checked.count }
    private var dirty: Bool {
        !lines.isEmpty && (selected != Set(lines.map(\.id)) || !choices.isEmpty || mode != .separate || accountID != initialAccountID)
    }
    /// Everything 记完还能花 and the drafts depend on, the clock included: crossing midnight or a scheduled
    /// posting (`timeRevision`) changes what saving would do without the ledger changing.
    private var selectionKey: String {
        let assignments = choices.keys.sorted().map { "\($0)=\(choices[$0]?.path ?? "")" }.joined(separator: ";")
        return mode.rawValue + ":" + selected.sorted().map(String.init).joined(separator: ",")
            + ":\(accountID?.uuidString ?? ""):\(store.ledger.ledgerRevision):\(store.ledger.timeRevision):\(previewClock):\(recognitionID):" + assignments
    }
    private var canSave: Bool {
        phase == .review && !preparing && account != nil && preparedKey == selectionKey && !prepared.isEmpty
    }
    /// The direction of the rows a merged entry is made of.
    private var mergedNature: Nature { checked.first?.draft.nature ?? .expense }
    private var mergedHint: CategoryAssignment? { shopHints[mergedNature] }

    private enum Phase: Equatable { case unavailable, reading, failed, review }
    /// Rows already read stay on the review whatever happens to a retake: its failure, AI becoming unavailable
    /// included, shows over them (SPEC 7, retake failed). Only with nothing read does unavailable take the sheet.
    private var phase: Phase {
        if lines.isEmpty, unavailable != nil { return .unavailable }
        if reading { return .reading }
        if lines.isEmpty { return failure != nil ? .failed : .reading }
        return .review
    }
    private var reviewFailure: ReceiptFailure? { ReceiptCapturePage.banner(unavailable: unavailable, failure: failure) }

    /// AI unavailable now outranks an older failure: its 再试一次 could do nothing, 去设置 can.
    static func banner(unavailable: String?, failure: ReceiptFailure?) -> ReceiptFailure? {
        unavailable.map { .setup($0) } ?? failure
    }

    var body: some View {
        ZStack {
            RevealSheetContainer(motion: motion, top: -RedrawSpec.receiptAboveSafeArea, dirty: dirty,
                                 askDiscard: { confirmingDiscard = true }, onClose: close) { atTop, bottom in
                sheet(atTop: atTop, bottom: bottom)
            }
            if pickingAccount {
                AccountListSheet(title: nil, accounts: accounts, selected: accountID, pick: { if let id = $0 { accountID = id } }, close: { pickingAccount = false })
            }
            if let picker = categoryPicker {
                EntrySheetOverlay(model: picker, onClose: { categoryPicker = nil }).id(picker.id)
            }
            if confirmingDiscard {
                RevealDiscardSheet(title: "不保存改动？", consequence: nil,
                                   keep: { confirmingDiscard = false; settingsAfterDiscard = false; store.navigation.dropCapture(askingFor); askingFor = nil },
                                   leave: leaveDraft)
            }
            if confirmingRetake {
                RevealDiscardSheet(title: "重拍？", consequence: "勾选和分类会清空。", leaveTitle: "重拍",
                                   keep: { confirmingRetake = false }, leave: { confirmingRetake = false; retake() })
            }
        }
        .task {
            guard fixture == nil, let photo, lines.isEmpty, !reading else { return }
            start(photo)
        }
        .onChange(of: photo) { _, photo in if let photo { start(photo) } }
        .onChange(of: motion.opened) { _, opened in if opened { RedrawRenderCounts.hit("receiptOpened") } }
        // Worked out once the reveal has settled, so the sheet's content is not drawn again while it opens.
        .task(id: motion.opened ? selectionKey : "") {
            guard motion.opened, let due = await prepare() else { return }
            // A draft dated a little ahead counts once its time comes: work the preview out again then.
            // Not on a scripted clock or a fixture's still frame: there time does not move, so nothing would change.
            guard fixture == nil, !Dates.clockIsScripted else { return }
            let before = Dates.now
            try? await Task.sleep(for: .seconds(max(1, due.timeIntervalSince(before))))
            if !Task.isCancelled, Dates.now > before { previewClock &+= 1 }
        }
        .onChange(of: canMerge) { _, can in if !can && mode == .merged { mode = .separate } }
        // A category picked for expenses does not carry over to merging income.
        .onChange(of: mergedNature) { _, _ in choices[-1] = nil }
        // Rows already read keep what they prepared: saving them needs no AI.
        .onChange(of: unavailable) { _, reason in if reason != nil { request?.cancel(); reading = false; if lines.isEmpty { prepared = [] } } }
        .onChange(of: store.ledger.current.id) { _, _ in request?.cancel(); close() }
        .onChange(of: store.ledger.locked) { _, locked in lockChanged(locked) }
        .onChange(of: dirty, initial: true) { _, dirty in store.navigation.updateDraft(requestID, dirty: dirty) }
        // A shortcut waits to open something else and this draft is the one to ask (`AppStore.requestCaptureSheet`).
        .onChange(of: store.navigation.captureAwaitingDiscard?.id) { _, _ in
            guard let pending = store.navigation.captureAwaitingDiscard, pending.owner == requestID else { return }
            askingFor = pending.id; confirmingDiscard = true
        }
        .onDisappear { request?.cancel() }
    }

    // MARK: Sheet

    private func sheet(atTop: Binding<Bool>, bottom: CGFloat) -> some View {
        let _ = RedrawRenderCounts.hit("receiptSheet")
        return VStack(spacing: .zero) {
            RevealSheetHeader(title: "拍小票") {
                if phase == .review || phase == .reading { retakeButton }
            }
            Group {
                switch phase {
                case .unavailable: unavailableBlock
                case .reading, .failed: photoBlock
                case .review: review(atTop: atTop, bottom: bottom)
                }
            }
            .transition(.opacity)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity), value: phase)
        .accessibilityIdentifier("receiptCapturePage")
    }

    private var retakeButton: some View {
        Button(action: requestRetake) {
            Text("重拍").dsText(DS.Font.tLabelStrong).foregroundStyle(reading ? DS.Color.ink3 : DS.Color.accentInk)
                .padding(.horizontal, DS.Space.s12)
                .frame(minHeight: DS.Size.tapMin)
                .contentShape(Rectangle())
        }
        .dsPressStyle()
        .disabled(reading)
        .accessibilityIdentifier("retakeReceipt")
    }

    // MARK: Reading and failing

    private var photoBlock: some View {
        VStack(spacing: DS.Space.s12) {
            ZStack(alignment: .bottom) {
                DS.Color.surface
                if let photo, let image = ReceiptPhotoImage.image(photo) {
                    image.resizable().scaledToFit()
                        .clipShape(.rect(cornerRadius: RedrawSpec.receiptPaperCorner, style: .continuous))
                        .padding(.vertical, RedrawSpec.receiptPaperVertical)
                        .padding(.horizontal, RedrawSpec.receiptPaperSide)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityHidden(true)
                }
                if phase == .reading { ReceiptReadingStatus().padding(.bottom, RedrawSpec.receiptStatusBottom) }
            }
            .frame(height: RedrawSpec.receiptPhotoExtent)
            .clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous))
            if let failure { failureBar(failure) }
        }
        .padding(.top, DS.Space.s4)
        .padding(.horizontal, DS.Space.s16)
    }

    private func failureBar(_ failure: ReceiptFailure) -> some View {
        HStack(spacing: DS.Space.s8) {
            DSIconView(icon: .warning, size: RedrawSpec.amberIcon, color: DS.Color.warnStrong).accessibilityHidden(true)
            Text(failure.reason).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.warnStrong)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DS.Space.s8)
            Button {
                switch failure {
                case .photo: requestRetake()
                case .setup: requestSettings()
                case .request: if let photo { start(photo) }
                }
            } label: {
                Text(failureAction(failure)).dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.warnStrong)
                    .padding(.horizontal, DS.Space.s12)
                    .frame(minHeight: DS.Size.tapMin)
                    .contentShape(Rectangle())
            }
            .dsPressStyle()
            .accessibilityIdentifier("receiptFailureAction")
        }
        .padding(.leading, DS.Space.s16 - DS.Space.s4)
        .padding(DS.Space.s4)
        .frame(minHeight: RedrawSpec.amberBarMin)
        .background(DS.Color.warnSoft, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("receiptFailure")
    }

    private func failureAction(_ failure: ReceiptFailure) -> String {
        switch failure {
        case .photo: "重拍"
        case .setup: "去设置"
        case .request: "再试一次"
        }
    }

    private var unavailableBlock: some View {
        VStack(spacing: DS.Space.s16) {
            DSIconView(icon: .aiSetup, size: RedrawSpec.receiptNoAIIcon, color: DS.Color.ink3)
                .accessibilityHidden(true)
            Text(unavailable ?? "").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: openSettings) {
                Text("去设置").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                    .padding(.horizontal, RedrawSpec.buttonSide)
                    .frame(minHeight: DS.Size.buttonH)
                    .dsPill(DS.Color.surface)
                    .contentShape(Capsule(style: .continuous))
            }
            .dsPressStyle()
            .accessibilityIdentifier("configureReceiptAI")
        }
        .padding(.horizontal, RedrawSpec.restoreSide)
        .padding(.top, RedrawSpec.receiptNoAITop)
        .frame(maxWidth: .infinity)
    }

    // MARK: Review

    private func review(atTop: Binding<Bool>, bottom: CGFloat) -> some View {
        VStack(spacing: .zero) {
            if let failure = reviewFailure {
                failureBar(failure).padding(.top, DS.Space.s4).padding(.horizontal, DS.Space.s16).transition(.opacity)
            }
            VStack(alignment: .leading, spacing: RedrawSpec.receiptTotalGap) {
                Text(Money.text(total, currency: false)).dsText(DS.Font.nHero).foregroundStyle(DS.Color.ink)
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(EntrySpec.amountMinimumScale)
                    .accessibilityIdentifier("receiptTotal")
                Text(summary).dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                    .accessibilityIdentifier("receiptSummary")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Space.s20)
            .padding(.top, RedrawSpec.receiptTotalTop).padding(.bottom, RedrawSpec.receiptTotalBottom)
            .animation(DSMotion.animation(.number, reduceMotion: reduced), value: total)
            ScrollView {
                    VStack(spacing: DS.Space.s12) {
                        rows
                        if mode == .merged { mergedCategory }
                        DSSegmented(choices: [(ReceiptEntryMode.separate, "分开记 \(checked.count) 笔"), (ReceiptEntryMode.merged, "合成 1 笔")],
                                    selection: $mode, width: nil, identifier: { "receiptMode_" + $0.rawValue },
                                    disabled: canMerge ? [] : [.merged])
                            .padding(.vertical, typeSize.isAccessibilitySize ? .zero : -(DS.Size.tapMin - DS.Size.pillH) / 2)
                    }
                    .padding(.horizontal, DS.Space.s16)
                    .padding(.bottom, DS.Space.s12)
                    .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: mode)
                }
                .scrollIndicators(.hidden)
                .modifier(RevealScrollTop(atTop: atTop))
                // The footer's own height (Home area included) is what the scroll keeps clear, whatever the type size.
                .safeAreaInset(edge: .bottom, spacing: .zero) { footer.padding(.bottom, bottom).background(DS.Color.bg) }
        }
        .animation(DSMotion.animation(.layout, reduceMotion: reduced, property: .opacity), value: reviewFailure)
    }

    private var summary: String {
        [shop, ImportStatementText.range(checked.map(\.draft.date)), "\(checked.count) 笔"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var rows: some View {
        VStack(spacing: .zero) {
            ForEach(lines) { line in
                row(line)
                    .overlay(alignment: .bottom) {
                        if line.id != lines.last?.id {
                            DS.Color.separator.frame(height: DS.Stroke.hairline)
                                .padding(.leading, DS.Space.s16 + RedrawSpec.receiptCheck + DS.Space.s16)
                        }
                    }
            }
        }
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
    }

    private func row(_ line: ReceiptLine) -> some View {
        let on = selected.contains(line.id)
        let large = typeSize.isAccessibilitySize
        return HStack(alignment: large ? .top : .center, spacing: DS.Space.s16) {
            Button { toggle(line.id) } label: {
                DSIconView(icon: on ? .radioOn : .radioOff, size: RedrawSpec.receiptCheck, color: on ? DS.Color.accent : DS.Color.ink3)
                    .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                    .contentShape(Rectangle())
            }
            .buttonStyle(EntryTactileButtonStyle(haptic: DSMotion.Haptic.toggle))
            .padding(-(DS.Size.tapMin - RedrawSpec.receiptCheck) / 2)
            .accessibilityLabel(line.draft.title + (on ? "，已选" : "，没选"))
            .accessibilityIdentifier("receiptSelect_\(line.id)")
            VStack(alignment: .leading, spacing: .zero) {
                Text(line.draft.title).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink)
                    .lineLimit(large ? nil : 1)
                    .fixedSize(horizontal: false, vertical: large)
                if mode == .separate { categoryLine(line) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text((line.draft.nature.inflow ? "+" : "") + Money.text(line.draft.amount, currency: false))
                .dsText(DS.Font.nSpine).foregroundStyle(DS.Color.ink).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, DS.Space.s16)
        .padding(.vertical, large ? DS.Space.s8 : .zero)
        .frame(minHeight: mode == .separate ? DS.Size.rowBill2 : DS.Size.rowBill)
        .opacity(on ? 1 : RedrawSpec.receiptUncheckedOpacity)
        .animation(DSMotion.animation(.control, reduceMotion: reduced), value: on)
    }

    private func categoryLine(_ line: ReceiptLine) -> some View {
        let assignment = choices[line.id] ?? line.hint
        return Button { pickCategory(id: line.id, nature: line.draft.nature, title: line.draft.title, current: assignment) } label: {
            HStack(spacing: DS.Space.s4) {
                DSIconView(icon: icon(assignment?.category, income: line.draft.nature.categoryIncome),
                           size: RedrawSpec.planRowChevron, color: DS.Color.ink3)
                Text(Classification.displayCategory(assignment?.subcategory ?? assignment?.category ?? Classification.pendingCategory))
                    .dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
            }
            .frame(minHeight: RedrawSpec.receiptCategoryLine)
            .contentShape(Rectangle())
        }
        .dsPressStyle()
        .padding(.vertical, -(DS.Size.tapMin - RedrawSpec.receiptCategoryLine) / 2)
        .accessibilityLabel(line.draft.title + "，分类")
        .accessibilityValue(assignment?.category ?? "")
        .accessibilityIdentifier("receiptCategory_\(line.id)")
    }

    private var mergedCategory: some View {
        let assignment = choices[-1] ?? mergedHint
        let nature = mergedNature
        let glyph = icon(assignment?.category, income: nature.categoryIncome)
        return Button { pickCategory(id: -1, nature: nature, title: shop, current: assignment) } label: {
            HStack(spacing: DS.Space.s8) {
                HStack(spacing: RedrawSpec.receiptShopGap) {
                    DSIconView(icon: glyph, size: DS.Size.icon, color: DS.Color.accentInk)
                    Text(shop).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink).lineLimit(1)
                }
                Spacer(minLength: DS.Space.s8)
                HStack(spacing: RedrawSpec.planValueGap) {
                    DSIconView(icon: glyph, size: RedrawSpec.planRowIcon, color: DS.Color.ink3)
                    Text(Classification.displayCategory(assignment?.subcategory ?? assignment?.category ?? Classification.pendingCategory))
                        .dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2).lineLimit(1)
                    DSIconView(icon: .chevron, size: RedrawSpec.planRowChevron, color: DS.Color.chevron)
                }
            }
            .padding(.horizontal, DS.Space.s16)
            .frame(minHeight: DS.Size.rowBill)
            .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            .contentShape(Rectangle())
        }
        .dsPressStyle()
        .accessibilityIdentifier("receiptCategory_merged")
        .transition(.opacity)
    }

    private var footer: some View {
        VStack(spacing: .zero) {
            Group {
                // Only a result for what is checked now: never the last account's or selection's while it recomputes.
                if let availableAfter, preparedKey == selectionKey {
                    Text(availableAfter < 0 ? "记完超支 \(Money.text(-availableAfter, currency: false))"
                                            : "记完还能花 \(Money.text(availableAfter, currency: false))")
                        .dsText(DS.Font.tSub).monospacedDigit()
                        .foregroundStyle(availableAfter < 0 ? DS.Color.warnInk : DS.Color.ink3)
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("receiptAvailableAfter")
                }
            }
            .frame(minHeight: RedrawSpec.receiptAvailableLine)
            Button { pickingAccount = true } label: {
                HStack(spacing: RedrawSpec.planValueGap) {
                    if let account { DSIconView(icon: account.kind.icon, size: RedrawSpec.planMoreChevron, color: DS.Color.ink2) }
                    Text(account?.name ?? "选账户").dsText(DS.Font.tPill).foregroundStyle(DS.Color.ink2).lineLimit(1)
                    DSIconView(icon: .chevronDown, size: RedrawSpec.planRowChevron, color: DS.Color.ink3)
                }
                .padding(.horizontal, DS.Space.s12)
                .frame(height: DS.Size.pillH)
                .background(DS.Color.surface, in: Capsule(style: .continuous))
                .frame(minHeight: DS.Size.tapMin)
                .contentShape(Rectangle())
            }
            .dsPressStyle()
            .padding(.vertical, -(DS.Size.tapMin - DS.Size.pillH) / 2)
            .padding(.bottom, DS.Space.s12)
            .accessibilityIdentifier("receiptAccount")
            RevealPrimaryButton(title: "记下 \(count) 笔", enabled: canSave, identifier: "saveReceiptEntries", action: save)
                .padding(.horizontal, DS.Space.s20)
        }
        .animation(DSMotion.animation(.number, reduceMotion: reduced), value: availableAfter)
    }

    private func icon(_ category: String?, income: Bool) -> DS.Icon {
        store.ledger.current.categories.first { $0.name == category && $0.income == income }?.entryIcon ?? .catOther
    }

    // MARK: Actions

    /// 重拍 with checks or categories changed asks first: a new photo's rows replace them.
    private func requestRetake() {
        if dirty { confirmingRetake = true } else { retake() }
    }

    private func toggle(_ id: Int) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func pickCategory(id: Int, nature: Nature, title: String, current: CategoryAssignment?) {
        // Only the category panel opens; nothing is written for this stand-in.
        var entry = Entry(date: Dates.now, amount: 0, nature: nature, accountID: accountID ?? UUID(), title: title,
                          category: current?.category ?? Classification.pendingCategory)
        entry.subcategory = current?.subcategory
        categoryPicker = store.categoryPicker(for: entry) { choices[id] = $0 }
    }

    /// 去设置 over rows with changes: the existing discard confirm first, never a silent loss.
    private func requestSettings() {
        if dirty { settingsAfterDiscard = true; confirmingDiscard = true } else { openSettings() }
    }

    private func leaveDraft() {
        if settingsAfterDiscard {
            // 去设置 wins: a shortcut that was also waiting goes.
            confirmingDiscard = false; store.navigation.updateDraft(requestID, leaving: true)
            settingsAfterDiscard = false; store.navigation.dropCapture(askingFor); askingFor = nil; openSettings(); return
        }
        // Leaving from now on: a shortcut arriving during the close spring opens at once. A newer one than this
        // confirm answers keeps the draft and is asked about.
        guard store.navigation.leaveDraft(requestID, answering: askingFor) else {
            askingFor = store.navigation.captureAwaitingDiscard?.id; return
        }
        confirmingDiscard = false; askingFor = nil
        motion.close(reduced: reduced) {
            // Nil if a newer shortcut took over meanwhile.
            let next = store.navigation.takeAfterLeave(requestID)
            close()
            if let next { store.requestCaptureSheet(next) }
        }
    }

    /// The settings push on the tab underneath: 导入 (which hosts this sheet when it opened from there) is dismissed
    /// first, so they do not open behind it.
    private func openSettings() {
        motion.close(reduced: reduced) {
            close()
            let presented = store.navigation.sheet != nil
            store.navigation.sheet = nil
            if presented { Task { @MainActor in store.navigation.tabRouteRequest = .aiSettings } }
            else { store.navigation.tabRouteRequest = .aiSettings }
        }
    }

    /// The lock hides this sheet without taking it down (`RevealSheetHosts`). What is in flight stops; panels on top
    /// fold away and stay folded after unlocking; a read the lock cut short starts again on unlock.
    private func lockChanged(_ locked: Bool) {
        if locked {
            categoryPicker = nil; pickingAccount = false
            confirmingDiscard = false; confirmingRetake = false; settingsAfterDiscard = false; askingFor = nil
            if reading { request?.cancel(); reading = false; readInterrupted = true }
        } else if readInterrupted {
            readInterrupted = false
            if let photo { start(photo) }
        }
    }

    private func start(_ data: Data) {
        guard unavailable == nil else { return }
        request?.cancel()
        // Reading from the moment it is scheduled, not from when the task first runs: a lock in between still
        // cancels it and starts it again on unlock. The rows on screen and what they prepared stay meanwhile.
        failure = nil
        guard !store.ledger.locked else { request = nil; reading = false; readInterrupted = true; return }
        reading = true
        request = Task { @MainActor in await recognize(data) }
    }

    @MainActor private func recognize(_ data: Data) async {
        guard !Task.isCancelled, !store.ledger.locked else { return }
        let ledger = store.ledger.current
        defer { if !Task.isCancelled { reading = false } }
        do {
            guard data.count <= RedrawSpec.receiptPhotoLimit else { throw ReceiptFailure.photo("图片超过 50 MB") }
            let receipt: ReceiptCandidate
            // The text recognition runs off the main actor; cancelling this read cancels it too.
            let ocr = Task.detached(priority: .userInitiated) { try ReceiptReader.recognize(data) }
            do { receipt = try await withTaskCancellationHandler { try await ocr.value } onCancel: { ocr.cancel() } }
            catch is CancellationError { throw CancellationError() }
            catch { throw ReceiptFailure.photo("没认出金额") }
            // Text but no amounts: nothing the AI returns could match the photo, so it is not asked.
            guard !receipt.amounts.isEmpty else { throw ReceiptFailure.photo("没认出金额") }
            try Task.checkCancellation()
            guard let transport = store.assistantTransport(for: ledger, feature: .receiptRecognition) else { throw ReceiptFailure.request("没连上 AI") }
            let recognized: RecognizedReceipt
            do {
                recognized = try await ReceiptRecognition.read(receipt, transport: transport, redactor: Redactor(ledger: ledger),
                                                               categories: ledger.categories, now: Dates.now)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw ReceiptCapturePage.classify(error)
            }
            try Task.checkCancellation()
            guard store.ledger.current.id == ledger.id, !store.ledger.locked, unavailable == nil else {
                throw ReceiptFailure.request("账本或设置刚变过")
            }
            recognitionID = UUID(); shop = recognized.shop; choices = [:]; mode = .separate; draftPhoto = data
            shopHints = [:]
            for nature in Set(recognized.lines.map(\.nature)) {
                shopHints[nature] = CategoryGuesser.guess(recognized.shop, nature: nature, in: ledger)
            }
            lines = recognized.lines.enumerated().map { index, draft in
                let assignment = recognized.assignments[index]
                let choice = assignment.flatMap { SubcategoryClassifier.valid($0, in: ledger, nature: draft.nature) ? $0 : nil }
                return ReceiptLine(id: index, draft: draft, hint: choice ?? CategoryGuesser.guess(draft.title, nature: draft.nature, date: draft.date, in: ledger))
            }
            selected = Set(lines.map(\.id))
        } catch let error as ReceiptFailure {
            if !Task.isCancelled { failure = error }
        } catch is CancellationError {
            if !Task.isCancelled { failure = .request("账本或设置刚变过") }
        } catch {
            if !Task.isCancelled { failure = .request("没连上 AI") }
        }
    }

    /// By type, not by message: the read's own reasons are the photo's, a refused key or a missing model are
    /// the settings', anything else is the request's.
    static func classify(_ error: Error) -> ReceiptFailure {
        if let error = error as? ReceiptReadError {
            return switch error {
            case .noAmounts: .photo("没认出金额")
            case .mismatch: .photo("金额对不上原图")
            }
        }
        if let error = error as? DeepSeekError {
            switch error {
            case .unauthorized: return .setup("AI 密钥用不了")
            case .modelUnavailable: return .setup("模型用不了")
            default: break
            }
        }
        return .request("没连上 AI")
    }

    /// 记完还能花 (negative: 超支) after saving `drafts` exactly as 记下 would, fixed flows it links included;
    /// nil while the balance it would start from is unknown.
    nonisolated static func availableAfter(_ drafts: [EntryDraft], in ledger: Ledger, now: Date) throws -> Int64? {
        var preview = ledger
        try QuickCapture.record(drafts, in: &preview, source: "截图记", withoutOpeningApp: false, now: now)
        AppStore.followUp(&preview, after: ledger, now: now)
        let period = Finance.spendableBreakdown(preview, now: now)
        if case .spentFallback = period.state { return nil }
        return period.rawR
    }

    /// Works out the drafts and 记完还能花 on the clock saving will use; returns the earliest draft time still ahead.
    @MainActor private func prepare() async -> Date? {
        guard !lines.isEmpty, let accountID, account != nil else { prepared = []; availableAfter = nil; return nil }
        let runID = UUID(); preparationID = runID
        preparing = true; preparedKey = nil
        defer { if preparationID == runID { preparing = false } }
        do {
            let checked = checked
            var drafts = try ReceiptTextParser.entryDrafts(from: checked.map(\.draft), shopName: shop, mode: mode,
                                                         in: store.ledger.current, accountID: accountID)
            for index in drafts.indices {
                // A pick replaces the whole assignment: a new main category never keeps the guessed subcategory.
                let choice = choices[mode == .merged ? -1 : checked[index].id]
                let assignment = choice ?? (mode == .merged ? mergedHint : checked[index].hint)
                if let assignment {
                    drafts[index].category = assignment.category
                    drafts[index].subcategory = assignment.subcategory
                }
                drafts[index].categoryUserEdited = choice != nil
            }
            // A fresh clock, as 记下 uses: the cached financial clock can lag, and treat a receipt from minutes ago as ahead.
            let ledger = store.ledger.current, revision = store.ledger.ledgerRevision, key = selectionKey, now = Dates.now
            let after: Int64?
            if drafts.isEmpty { after = nil }
            else if let before = fixture?.receiptAvailableBefore {
                after = before - drafts.reduce(Int64(0)) { $0 + ($1.nature.inflow ? -$1.amount : $1.amount) }
            } else {
                after = (try? await Task.detached(priority: .userInitiated) {
                    try ReceiptCapturePage.availableAfter(drafts, in: ledger, now: now)
                }.value) ?? nil
            }
            guard !Task.isCancelled, preparationID == runID, revision == store.ledger.ledgerRevision, key == selectionKey else { return nil }
            // A draft's time passed while this was worked out: the result counted it as ahead, so it is thrown away
            // and worked out again at once.
            let later = Dates.now
            if drafts.contains(where: { $0.date > now && $0.date <= later }) { previewClock &+= 1; return nil }
            prepared = drafts; availableAfter = after; preparedKey = key
            return drafts.map(\.date).filter { $0 > later }.min()
        } catch {
            if !Task.isCancelled, preparationID == runID { prepared = []; availableAfter = nil }
            return nil
        }
    }

    private func save() {
        guard canSave, !saved, fixture == nil else { return }
        let drafts = prepared, bytes = draftPhoto
        if store.update("拍小票", { ledger in
            let ids = try QuickCapture.record(drafts, in: &ledger, source: "截图记", withoutOpeningApp: false)
            if let bytes {
                let compressed = ImageCompression.compress(bytes, name: "截图.png")
                let attachment = Attachment(name: compressed.name, data: compressed.data)
                ledger.attachments.append(attachment)
                let saved = Set(ids)
                for index in ledger.entries.indices where saved.contains(ledger.entries[index].id) { ledger.entries[index].attachmentID = attachment.id }
            }
        }) {
            saved = true
            store.setEntrySaveToast("已记下 \(drafts.count) 笔")
            store.navigation.updateDraft(requestID, saved: true)
            motion.close(reduced: reduced, sealed: true, onClose: close)
        }
    }
}

/// 正在读小票: three dots breathing one after another. Still under Reduce Motion.
private struct ReceiptReadingStatus: View {
    @Environment(\.dsReduceMotion) private var reduced

    var body: some View {
        TimelineView(.animation(paused: reduced || RedrawFixture.current != nil)) { tick in
            let phase = reduced || RedrawFixture.current != nil ? 0 : tick.date.timeIntervalSinceReferenceDate / RedrawSpec.receiptBreath
            HStack(spacing: RedrawSpec.planValueGap) {
                ForEach(0..<3, id: \.self) { index in
                    Circle().fill(DS.Color.accent)
                        .frame(width: RedrawSpec.receiptDot, height: RedrawSpec.receiptDot)
                        .opacity(opacity(index, phase: phase))
                }
            }
        }
        .padding(.horizontal, DS.Space.s16)
        .frame(height: DS.Size.pillH)
        .background(DS.Color.raised, in: Capsule(style: .continuous))
        .dsShadow(DS.Shadow.float)
        .accessibilityElement()
        .accessibilityLabel("正在读小票")
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("receiptReading")
    }

    /// The board's still frame (1, 0.6, 0.3) is phase 0; each dot trails the one before by a third of a breath,
    /// easing between the three levels.
    private func opacity(_ index: Int, phase: Double) -> Double {
        let levels = RedrawSpec.receiptDotLevels
        var t = (phase - Double(index) / 3).truncatingRemainder(dividingBy: 1)
        if t < 0 { t += 1 }
        // Bright at t = 0, dim at ⅓, middling at ⅔, then back: a smooth loop through the board's three levels.
        let points = [levels[0], levels[2], levels[1], levels[0]]
        let scaled = t * 3, i = min(2, Int(scaled)), f = scaled - Double(i)
        let eased = f * f * (3 - 2 * f)
        return points[i] + (points[i + 1] - points[i]) * eased
    }
}

enum ReceiptPhotoImage {
    static func image(_ data: Data) -> Image? {
        #if os(iOS)
        UIImage(data: data).map { Image(uiImage: $0) }
        #else
        nil
        #endif
    }
}

/// Camera access, settled before the camera or library is chosen: a first-time 不允许 falls back to the library
/// in the same attempt instead of a black camera.
enum ReceiptPhotoAccess {
    static var cameraUsable: Bool {
        #if os(iOS)
        UIImagePickerController.isSourceTypeAvailable(.camera) && Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
        #else
        false
        #endif
    }
    static var undetermined: Bool { cameraUsable && AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined }
    static func ask() async {
        guard undetermined else { return }
        _ = await AVCaptureDevice.requestAccess(for: .video)
    }
}

#if os(iOS)
/// The camera when the phone has one and may use it, else the photo library; `nil` when the person backs out.
private struct ReceiptPhotoSource: UIViewControllerRepresentable {
    let finish: (Data?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIViewController {
        // Denied or restricted, the camera would only show a black screen: the library instead.
        if ReceiptPhotoAccess.cameraUsable, AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            let controller = UIImagePickerController()
            controller.sourceType = .camera
            controller.delegate = context.coordinator
            return controller
        }
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate, PHPickerViewControllerDelegate {
        let finish: (Data?) -> Void
        init(finish: @escaping (Data?) -> Void) { self.finish = finish }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9))
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { finish(nil); return }
            provider.loadObject(ofClass: UIImage.self) { [finish] object, _ in
                let data = (object as? UIImage)?.jpegData(compressionQuality: 0.9)
                Task { @MainActor in finish(data) }
            }
        }
    }
}
#endif
