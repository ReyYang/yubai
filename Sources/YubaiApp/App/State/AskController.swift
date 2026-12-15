import SwiftUI
import Observation
import UserNotifications
import YubaiCore
import YubaiDesignSystem

/// 问余白：对话、正在打开的问余白请求、记忆整理进度，以及本机记下的最近问题。
/// 只由问余白页面和 AppStore（`openAsk`、换账本时 `reset`）改。
@MainActor @Observable final class AskController {
    /// 问余白 is open. Set through `AppStore.openAsk`.
    var request: AskRequest?
    var reflectingMemories = false

    private(set) var messages: [AskMessage] = []
    private(set) var busy = false
    private(set) var runningLabel = ""
    /// The last request failed; the header shows 「AI 未连接」 until one succeeds.
    private(set) var failed = false
    /// Short factual cause shown at the bottom of a local fallback card (4B).
    private(set) var failureReason: String? = nil
    var draft = ""
    /// What 确认 did to each applied change card (全部生效 / 部分跳过 / 未生效), keyed by change id.
    private(set) var outcomes: [UUID: AskApplyOutcome] = [:]
    @ObservationIgnored private var session = AskYubaiSession()
    @ObservationIgnored private var day = Dates.day(Dates.now)
    @ObservationIgnored private var ledgerID: UUID?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored let connectivity = AskConnectivity()

    func expireIfNeeded(ledgerID current: UUID) {
        if day != Dates.day(Dates.now) || (ledgerID != nil && ledgerID != current) { reset() }
        ledgerID = current
    }

    func reset() {
        cancel(); messages = []; session = AskYubaiSession(); day = Dates.day(Dates.now); failed = false; failureReason = nil; draft = ""
        outcomes = [:]
    }

    func record(_ outcome: AskApplyOutcome, for changeID: UUID) { outcomes[changeID] = outcome }

    func cancel() { task?.cancel(); task = nil; busy = false }

    func clearFailure() { failed = false; failureReason = nil }

    /// Fixture boards only.
    func seed(_ messages: [AskMessage], failed: Bool = false, busy: Bool = false, label: String = "") {
        self.messages = messages; self.failed = failed; self.busy = busy; runningLabel = label
    }

    func available(_ store: AppStore, feature: AIFeature = .answers) -> Bool {
        store.aiAvailability(for: feature) == .available && connectivity.connected && !failed
            && IntelligenceRuntime.cloud.unavailableModel == nil
    }

    static func reasonText(for error: Error) -> String {
        if let dsError = error as? DeepSeekError {
            switch dsError {
            case .unauthorized: return "密钥无效"
            case .insufficientBalance: return "账号余额不足"
            case .network: return "网络不通"
            case .modelUnavailable: return "模型暂不可用"
            case .http, .invalidResponse: return "连不上 DeepSeek"
            }
        }
        return "连不上 DeepSeek"
    }

    func offlineReason(_ store: AppStore, feature: AIFeature = .answers) -> String? {
        if !connectivity.connected { return "网络不通" }
        if let failureReason { return failureReason }
        switch store.aiAvailability(for: feature) {
        case .unavailable(.cloudOff): return "未启用云端 AI"
        case .unavailable(.missingKey): return "还没设 AI 密钥"
        case .unavailable: return nil
        case .available:
            if IntelligenceRuntime.cloud.unavailableModel != nil { return "模型暂不可用" }
            if IntelligenceRuntime.cloud.keyHealth == .unauthorized { return "密钥无效" }
            if IntelligenceRuntime.cloud.keyHealth == .insufficientBalance { return "账号余额不足" }
            return nil
        }
    }

    func send(_ raw: String, store: AppStore) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !store.ledger.locked, !text.isEmpty else { return }
        expireIfNeeded(ledgerID: store.ledger.current.id)
        let ledger = store.ledger.current, now = store.ledger.financialNow
        let feature = AIFeature.answers
        draft = ""
        messages.append(AskMessage(kind: .user(text)))
        store.ask.recordQuestion(text)
        let days = HomeDisplay.daysLeft(Finance.spendableBreakdown(ledger, now: now))
        func answerLocally(reason: String?) {
            let answer = AskLocal.answer(text, in: ledger, daysLeft: days, now: now)
            if case .purchase = answer { messages.append(AskMessage(kind: .local(answer, needsAI: true, reason: reason))) }
            else { messages.append(AskMessage(kind: .local(answer, needsAI: false, reason: reason))) }
        }
        failed = false; failureReason = nil
        guard available(store, feature: feature), let transport = store.assistantTransport(for: ledger, feature: feature) else {
            answerLocally(reason: offlineReason(store, feature: feature)); return
        }
        let question = text
        busy = true; runningLabel = AskLocal.runningLabel(question, in: ledger, now: now)
        let session = session, tone = store.ledger.preferences.tone
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let reply = try await session.ask(question, ledger: ledger, transport: transport, tone: tone)
                try Task.checkCancellation()
                // The ledger, the lock and the AI switch must be what they were when the question left.
                guard store.ledger.current == ledger, !store.ledger.locked, available(store, feature: feature) else {
                    draft = text; self.session = AskYubaiSession(); return
                }
                let considered = reply.purchaseJudgment.flatMap { purchase in
                    reply.purchaseVerdict != nil && Finance.bigPurchase(ledger, amount: purchase.amount, now: now) != nil ? purchase : nil
                }
                if !reply.rememberedNotes.isEmpty || !reply.updatedNotes.isEmpty || !reply.usedMemoryIDs.isEmpty || !reply.proposedChangeSets.isEmpty || considered != nil {
                    guard store.update("记下问答", recordUndo: false, entryMotion: false, showToast: false, { ledger in
                        try Memory.apply(reply, to: &ledger)
                        ledger.pendingChanges.append(contentsOf: reply.proposedChangeSets)
                        if let purchase = considered, let verdict = reply.purchaseVerdict {
                            try Wishlist.keepConsidered(fromVerdict: verdict, title: purchase.title, amount: purchase.amount,
                                                        category: purchase.category, subcategory: purchase.subcategory, in: &ledger, now: now)
                        }
                    }) else { draft = text; self.session = AskYubaiSession(); return }
                }
                messages.append(AskMessage(kind: .reply(reply, question: text)))
            } catch is CancellationError {
                if !Task.isCancelled { draft = text; self.session = AskYubaiSession() }
            } catch {
                failed = true
                let reason = Self.reasonText(for: error)
                failureReason = reason
                answerLocally(reason: reason)
            }
        }
    }

    // MARK: 最近问过的（只存问题文字和时间，本机）
    /// The open ledger, kept current by `AppStore`; questions are stored per ledger.
    @ObservationIgnored var questionsLedgerID = UUID()
    private(set) var questionsRevision = 0
    private var recentQuestionsKey: String { "yubai.recentQuestions." + questionsLedgerID.uuidString }
    var recentQuestions: [(text: String, date: Date)] {
        _ = questionsRevision
        let raw = UserDefaults.standard.array(forKey: recentQuestionsKey) as? [[String: Any]] ?? []
        return raw.compactMap { item -> (text: String, date: Date)? in
            guard let text = item["t"] as? String, let stamp = item["d"] as? Double else { return nil }
            return (text: text, date: Date(timeIntervalSince1970: stamp))
        }
    }
    func recordQuestion(_ text: String, at date: Date = Dates.now) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        var rows = recentQuestions.filter { $0.text != clean }
        rows.insert((text: clean, date: date), at: 0)
        let stored: [[String: Any]] = rows.prefix(10).map { ["t": $0.text, "d": $0.date.timeIntervalSince1970] }
        UserDefaults.standard.set(stored, forKey: recentQuestionsKey)
        questionsRevision &+= 1
    }
}
