import Foundation
import Observation
import YubaiCore
import YubaiDesignSystem
import os
#if os(iOS)
import BackgroundTasks
import UIKit
#endif

/// Owns the system assertion for one explicit run; the organizer remains the
/// same async checkpoint pipeline whether or not submission succeeds.
@MainActor final class ImportOrganizationExecution {
    let requestController = ImportRequestController()
    var aborted = false
    private static let logger = Logger(subsystem: "app.yubai.personal", category: "background-organize")
    let id: UUID
    let before: Ledger
    private var progress: ImportOrganizationProgress
    private var heartbeat: ImportOrganizationHeartbeat
    private var heartbeatTask: Task<Void, Never>?
    private let cancel: @MainActor () -> Void
    private var completion: Bool?
    private let authorizedConfiguration: DeepSeekConfiguration?
    #if os(iOS)
    private let identifier: String
    private var backgroundTask: BGContinuedProcessingTask?
    private var originalIdleTimerDisabled: Bool?
    private var submitted = false
    #endif

    init(id: UUID, before: Ledger, progress: ImportOrganizationProgress, cancel: @escaping @MainActor () -> Void) {
        self.id = id; self.before = before; self.progress = progress; self.cancel = cancel
        heartbeat = ImportOrganizationHeartbeat(progress: progress)
        authorizedConfiguration = IntelligenceRuntime.cloud.configuration
        #if os(iOS)
        identifier = "app.yubai.personal.organizeImports." + id.uuidString
        #endif
    }
    func start() -> Bool {
        let logger = Self.logger
        let executionID = id.uuidString
        #if os(iOS)
        originalIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        #if DEBUG && targetEnvironment(simulator)
        if UITestSupport.script != nil && !UITestSupport.allowsBackground {
            logger.info("run=\(executionID, privacy: .public) start=false: simulator UI script disallows background")
            return false
        }
        #endif
        guard progress.total > 0 else {
            logger.info("run=\(executionID, privacy: .public) start=false: progress.total=\(self.progress.total, privacy: .public)")
            return false
        }
        guard UIApplication.shared.applicationState == .active else {
            logger.info("run=\(executionID, privacy: .public) start=false: applicationState=\(UIApplication.shared.applicationState.rawValue, privacy: .public) (not active)")
            return false
        }
        // Register/submit the concrete suffix of Info.plist's bundle-ID wildcard
        // immediately on the user action. .fail avoids a detached, queued rerun.
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main, launchHandler: { [weak self] task in
            logger.info("run=\(executionID, privacy: .public) launch handler called at=\(Date().ISO8601Format(), privacy: .public)")
            // The scheduler guarantees .main here; BGTask is not Sendable.
            nonisolated(unsafe) let deliveredTask = task
            MainActor.assumeIsolated {
                guard let self, let task = deliveredTask as? BGContinuedProcessingTask else {
                    logger.error("run=\(executionID, privacy: .public) launch handler rejected: execution released or unexpected task type")
                    deliveredTask.setTaskCompleted(success: false); return
                }
                self.attach(task)
            }
        })
        logger.info("run=\(executionID, privacy: .public) register success=\(registered, privacy: .public) identifier=\(self.identifier, privacy: .public)")
        guard registered else { return false }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: "整理导入记录", subtitle: progress.subtitle)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            logger.info("run=\(executionID, privacy: .public) submit succeeded; start=true")
            submitted = true
            startHeartbeat()
            return true
        }
        catch {
            let error = error as NSError
            logger.error("run=\(executionID, privacy: .public) submit failed; start=false domain=\(error.domain, privacy: .public) code=\(error.code, privacy: .public) localizedDescription=\(error.localizedDescription, privacy: .public)")
            return false
        }
        #else
        logger.info("run=\(executionID, privacy: .public) start=false: non-iOS platform")
        return false
        #endif
    }
    func configurationForTransport() -> DeepSeekConfiguration? {
        #if os(iOS)
        if UIApplication.shared.applicationState != .active {
            // Keep this run's foreground-authorized key in memory: the existing
            // WhenUnlocked Keychain item cannot be reread after device lock.
            return authorizedConfiguration
        }
        #endif
        return IntelligenceRuntime.cloud.configuration
    }
    func update(_ progress: ImportOrganizationProgress) {
        self.progress = progress; heartbeat.update(progress); reportProgress()
    }
    func requestActivity(_ event: ImportOrganizer.RequestEvent) {
        heartbeat.receive(event); reportProgress()
    }
    private func startHeartbeat() {
        heartbeatTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
                guard let self, self.completion == nil else { return }
                self.heartbeat.tick(); self.reportProgress()
            }
        }
    }
    private func reportProgress() {
        #if os(iOS)
        backgroundTask?.progress.totalUnitCount = heartbeat.totalUnits
        backgroundTask?.progress.completedUnitCount = heartbeat.completedUnits
        backgroundTask?.updateTitle("整理导入记录", subtitle: progress.subtitle)
        #endif
    }
    func finish(success: Bool) {
        Self.logger.info("run=\(self.id.uuidString, privacy: .public) finish(success: \(success, privacy: .public)) alreadyFinished=\(self.completion != nil, privacy: .public)")
        guard completion == nil else { return }
        completion = success
        heartbeatTask?.cancel(); heartbeatTask = nil
        #if os(iOS)
        if let backgroundTask {
            if success { backgroundTask.progress.completedUnitCount = backgroundTask.progress.totalUnitCount }
            backgroundTask.expirationHandler = nil
            backgroundTask.setTaskCompleted(success: success)
            self.backgroundTask = nil
        } else if submitted {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        }
        if let originalIdleTimerDisabled {
            UIApplication.shared.isIdleTimerDisabled = originalIdleTimerDisabled
            self.originalIdleTimerDisabled = nil
        }
        #endif
    }
    #if os(iOS)
    private func attach(_ task: BGContinuedProcessingTask) {
        backgroundTask = task
        update(progress)
        if let completion {
            task.setTaskCompleted(success: completion)
            backgroundTask = nil
            return
        }
        let logger = Self.logger
        let executionID = id.uuidString
        task.expirationHandler = { [weak self] in
            logger.info("run=\(executionID, privacy: .public) expiration triggered at=\(Date().ISO8601Format(), privacy: .public)")
            Task { @MainActor in
                guard let self, self.completion == nil else { return }
                // System Stop and resource expiration share the in-app Stop path.
                self.cancel()
                self.finish(success: false)
            }
        }
    }
    #endif
}

@MainActor enum IntelligenceRuntime {
    static let cloud = CloudAIStatus()
    static var isConfigured: Bool {
        #if DEBUG && targetEnvironment(simulator)
        // Fixture boards stand in for a saved fake key; no request is sent from them.
        if let fixture = AskFixture.current, UITestSupport.script == nil { return fixture.aiConnected }
        if let configured = UITestSupport.configuredKeyOverride { return configured }
        #endif
        return cloud.configured
    }
}

enum CloudKeyHealth: Equatable {
    case unverified
    case connected
    case unauthorized
    case insufficientBalance
    case network
    case failed

    var pillTitle: String {
        switch self {
        case .unverified: return "未验证"
        case .connected: return "已连接"
        case .unauthorized: return "密钥无效"
        case .insufficientBalance: return "余额不足"
        case .network: return "连不上"
        case .failed: return "连接失败"
        }
    }

    var isWarning: Bool {
        switch self {
        case .unauthorized, .insufficientBalance, .network, .failed: return true
        case .unverified, .connected: return false
        }
    }

    var rowWarning: String? {
        switch self {
        case .unauthorized: return "密钥无效"
        case .insufficientBalance: return "余额不足"
        default: return nil
        }
    }

    init(check: DeepSeekKeyCheckResult) {
        switch check {
        case .connected: self = .connected
        case .unauthorized: self = .unauthorized
        case .insufficientBalance: self = .insufficientBalance
        case .network: self = .network
        case .serverError, .invalidResponse: self = .failed
        }
    }
}

@MainActor @Observable final class CloudAIStatus {
    private static let unavailableKey = "DeepSeek.unavailableModel"
    var model = DeepSeekConfiguration.modelName()
    private(set) var configured = false
    private(set) var hasKeychainKey = false
    private(set) var configuration: DeepSeekConfiguration?
    private(set) var unavailableModel: String? = UserDefaults.standard.string(forKey: CloudAIStatus.unavailableKey)
    private(set) var keyHealth: CloudKeyHealth = .unverified
    @ObservationIgnored private var configurationRevision = 0
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    init() { refresh() }
    func refresh() {
        model = DeepSeekConfiguration.modelName()
        configurationRevision &+= 1
        let revision = configurationRevision
        #if DEBUG && targetEnvironment(simulator)
        if UITestSupport.script != nil { unavailableModel = nil }
        if let override = UITestSupport.configuredKeyOverride {
            configured = override; return
        }
        #endif
        // Security's synchronous IPC must not run while Home builds its task
        // identity (including on the first access to IntelligenceRuntime.cloud).
        statusTask = Task { [weak self] in
            let value = await APIKeyStore.shared.status()
            guard let self, self.configurationRevision == revision else { return }
            let keyChanged = self.configuration?.apiKey != value.configuration?.apiKey
            self.configuration = value.configuration
            self.hasKeychainKey = value.hasKeychainKey
            self.configured = value.configuration != nil
            if keyChanged {
                self.keyHealth = .unverified
                self.clear()
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        if UITestSupport.script != nil { return }
        #endif
        if unavailableModel != model { clear() }
    }
    func waitForRefresh() async { await statusTask?.value }
    func clearUnavailable() {
        clear()
        if keyHealth.isWarning { keyHealth = .unverified }
    }
    func recordKeyCheck(_ result: DeepSeekKeyCheckResult) {
        keyHealth = CloudKeyHealth(check: result)
        if case .connected = result { clear() }
    }
    func setKeyHealth(_ health: CloudKeyHealth) {
        keyHealth = health
        if health == .connected { clear() }
    }
    func saveModel(_ name: String) throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 200, !clean.contains(where: { $0.isNewline }) else { throw YubaiError.invalid("请输入有效的模型名字。") }
        UserDefaults.standard.set(clean, forKey: DeepSeekConfiguration.modelPreferenceKey)
        model = DeepSeekConfiguration.modelName(); configuration?.model = model; clear()
    }
    func succeeded(model: String) {
        keyHealth = .connected
        guard model == DeepSeekConfiguration.modelName() else { return }
        clear()
    }
    func failed(_ error: Error, model: String) {
        if let failure = error as? DeepSeekError {
            switch failure {
            case .unauthorized: keyHealth = .unauthorized
            case .insufficientBalance: keyHealth = .insufficientBalance
            case .network: keyHealth = .network
            case .modelUnavailable:
                if model == DeepSeekConfiguration.modelName() {
                    unavailableModel = model; UserDefaults.standard.set(model, forKey: Self.unavailableKey)
                }
            case .http, .invalidResponse: break
            }
        }
    }
    private func clear() { unavailableModel = nil; UserDefaults.standard.removeObject(forKey: Self.unavailableKey) }
}

struct ActiveLedgerTransport: ChatTransport {
    let base: any ChatTransport
    var model: String? = nil
    var staleMessage: String? = nil
    let isCurrent: @MainActor @Sendable () -> Bool
    func send(_ request: ChatRequest) async throws -> ChatMessage {
        try Task.checkCancellation()
        guard await isCurrent() else {
            if let staleMessage { throw YubaiError.invalid(staleMessage) }
            throw CancellationError()
        }
        let reply: ChatMessage
        do {
            reply = try await base.send(request)
            if let model { await IntelligenceRuntime.cloud.succeeded(model: model) }
        } catch {
            if let model { await IntelligenceRuntime.cloud.failed(error, model: model) }
            throw error
        }
        guard await isCurrent() else {
            if let staleMessage { throw YubaiError.invalid(staleMessage) }
            throw CancellationError()
        }
        return reply
    }
}

/// Rebuild the backend with current feature preferences immediately before every request.
private struct FeatureCloudTransport: ChatTransport {
    let backend: @MainActor @Sendable () -> (any ChatTransport)?
    func send(_ request: ChatRequest) async throws -> ChatMessage {
        try Task.checkCancellation()
        guard let transport = await backend() else { throw CancellationError() }
        return try await transport.send(request)
    }
}

@MainActor extension AppStore {
    /// One reason for 「AI 未连接」 everywhere: cloud off, or on without a key.
    func aiAvailability(for feature: AIFeature = .answers) -> ModelAvailability {
        DeepSeekProvider.status(preferences: ledger.preferences, feature: feature, keyConfigured: IntelligenceRuntime.isConfigured)
    }
    func assistantTransport(for snapshot: Ledger, feature: AIFeature = .answers, reportingLedgerChanges: Bool = false, preparedRedactor: Redactor? = nil) -> (any ChatTransport)? {
        let revision = ledger.ledgerRevision
        let continuingOrganization = reportingLedgerChanges && organizer.continuesInBackground
        guard ledger.preferences.isAIEnabled(for: feature), !ledger.locked || continuingOrganization, reportingLedgerChanges || IntelligenceRuntime.cloud.unavailableModel == nil else { return nil }
        #if DEBUG && targetEnvironment(simulator)
        if let script = UITestSupport.script {
            guard IntelligenceRuntime.isConfigured else { return nil }
            return ActiveLedgerTransport(base: UITestTransport(script: script), staleMessage: reportingLedgerChanges ? ImportOrganizer.ledgerChangedMessage : nil) {
                (reportingLedgerChanges || self.ledger.ledgerRevision == revision) && self.ledger.preferences.isAIEnabled(for: feature) && (!self.ledger.locked || (continuingOrganization && self.organizer.continuesInBackground))
            }
        }
        #endif
        let configuration = continuingOrganization ? organizer.execution?.configurationForTransport() : IntelligenceRuntime.cloud.configuration
        guard let configuration else { return nil }
        let snapshotConfiguration = configuration
        let redactor = preparedRedactor ?? Redactor(ledger: snapshot)
        let live = FeatureCloudTransport { [weak self] in
            guard let self, self.ledger.preferences.isAIEnabled(for: feature), !self.ledger.locked || (continuingOrganization && self.organizer.continuesInBackground) else { return nil }
            // Every cloud request goes through the router so the 「云端能看到」 switches apply.
            let preferences = self.ledger.preferences
            func routed(_ configuration: DeepSeekConfiguration) -> any ChatTransport {
                ModelRouter.configured(preferences: preferences, feature: feature, ledger: snapshot,
                                       transport: CloudBackend(client: DeepSeekClient(configuration: configuration, redactor: redactor)))
            }
            #if os(iOS)
            if continuingOrganization && UIApplication.shared.applicationState != .active {
                guard let authorized = self.organizer.execution?.configurationForTransport() else { return nil }
                return routed(authorized)
            }
            #endif
            guard let configuration = IntelligenceRuntime.cloud.configuration else { return nil }
            return routed(configuration)
        }
        return ActiveLedgerTransport(base: live, model: reportingLedgerChanges ? nil : configuration.model, staleMessage: reportingLedgerChanges ? ImportOrganizer.ledgerChangedMessage : nil) {
            let configuration = continuingOrganization ? self.organizer.execution?.configurationForTransport() : IntelligenceRuntime.cloud.configuration
            return (reportingLedgerChanges || self.ledger.ledgerRevision == revision) && self.ledger.preferences.isAIEnabled(for: feature) && (!self.ledger.locked || (continuingOrganization && self.organizer.continuesInBackground)) && (reportingLedgerChanges ? configuration?.baseURL == snapshotConfiguration.baseURL && configuration?.apiKey == snapshotConfiguration.apiKey : configuration == snapshotConfiguration)
        }
    }
    // Called only by the now-page's explicit organization button.
    func startOrganizingPendingImports() {
        guard organizer.pendingTask == nil, organizer.execution == nil, !organizer.preparing, !organizer.organizingPendingImports, organizer.organizingBatchID == nil,
              !ledger.locked, ledger.loadFailure == nil, ledger.preferences.isAIEnabled(for: .importClassification) else { return }
        let ids = ledger.pendingOrganization.batchIDs
        guard !ids.isEmpty else { return }
        organizer.pendingTask = Task { @MainActor in
            defer { organizer.pendingTask = nil }
            await organizePendingImports()
        }
    }
    func stopOrganizingImports() {
        organizer.pendingTask?.cancel()
        organizer.importTask?.cancel()
        organizer.execution?.finish(success: false)
    }
    @discardableResult private func beginImportOrganization(batchIDs: [UUID]) async -> Bool {
        guard !organizer.preparing, canEditLedger(), ledger.loadFailure == nil else { return false }
        organizer.preparing = true
        defer { organizer.preparing = false }
        // Preserve the window's first pre-run recovery; gzip and pruning stay off MainActor.
        // Edits made during preparation are handled by fresh request snapshots.
        await flushPersistence()
        let before = ledger.current, repository = sync.localRepository
        let preparation = ledger.ledgerWriter.submit(invalidatingOnFailure: false) {
            try repository.preserveRecovery(before, reason: "导入整理")
        }
        do {
            try await preparation.value
            try Task.checkCancellation()
        } catch {
            if !(error is CancellationError) { self.navigation.error = error.localizedDescription }
            return false
        }
        let progress = ImportOrganizationProgress(completed: 0, total: batchIDs.reduce(0) {
            $0 + ImportOrganizer.pendingEntryIDs(in: ledger.current, batchID: $1).count
        })
        organizer.progress = progress
        setOrganizingBatches(Set(batchIDs))
        let id = UUID()
        let execution = ImportOrganizationExecution(id: id, before: ledger.current, progress: progress) { [weak self] in
            guard let self, self.organizer.execution?.id == id else { return }
            for batchID in self.ledger.organizingBatchIDs {
                self.organizer.errors[batchID] = ImportOrganizer.failureMessage(ImportOrganizer.Failure.backgroundExpired)
            }
            self.stopOrganizingImports()
        }
        organizer.execution = execution
        organizer.continuesInBackground = execution.start()
        return true
    }
    private func finishImportOrganization() {
        let complete = organizer.progress.map { $0.completed == $0.total } ?? false
        organizer.execution?.finish(success: complete && !Task.isCancelled &&
            ledger.organizingBatchIDs.allSatisfy { organizer.errors[$0] == nil })
        organizer.execution = nil
        organizer.continuesInBackground = false
        setOrganizingBatches([])
        organizer.progress = nil
    }
    func organizePendingImports() async {
        // A synchronous button submission may already own this run. Always
        // release it even if settings changed before the Task's first turn.
        guard !organizer.organizingPendingImports, organizer.organizingBatchID == nil else { return }
        defer { organizer.organizingPendingImports = false; finishImportOrganization() }
        guard !Task.isCancelled, !ledger.locked || organizer.continuesInBackground,
              ledger.loadFailure == nil, ledger.preferences.isAIEnabled(for: .importClassification) else { return }
        let ids = ledger.current.imports.filter {
            $0.needsOrganization == true && $0.undoneAt == nil && (organizer.execution == nil || ledger.organizingBatchIDs.contains($0.id))
        }.map(\.id)
        if organizer.execution == nil, !(await beginImportOrganization(batchIDs: ids)) { return }
        organizer.organizingPendingImports = true
        for id in ids {
            guard !Task.isCancelled else { return }
            await organizeImport(id)
            if organizer.execution?.aborted == true { return }
        }
    }
    func organizeImport(_ batchID: UUID) async {
        guard !Task.isCancelled, organizer.importTask == nil else { return }
        let ownsExecution = organizer.execution == nil
        if ownsExecution {
            guard !ledger.locked, ledger.loadFailure == nil, ledger.preferences.isAIEnabled(for: .importClassification),
                  ledger.current.imports.contains(where: { $0.id == batchID && $0.needsOrganization == true && $0.undoneAt == nil }) else { return }
            guard await beginImportOrganization(batchIDs: [batchID]) else { return }
        }
        let task = Task { @MainActor in await performImportOrganization(batchID) }
        organizer.importTask = task
        defer {
            organizer.importTask = nil
            if ownsExecution { finishImportOrganization() }
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: { task.cancel() }
    }
    private func performImportOrganization(_ batchID: UUID) async {
        guard !Task.isCancelled, organizer.organizingBatchID == nil, !ledger.locked || organizer.continuesInBackground,
              let batch = ledger.current.imports.first(where: { $0.id == batchID }), batch.needsOrganization == true,
              batch.undoneAt == nil, ledger.preferences.isAIEnabled(for: .importClassification),
              IntelligenceRuntime.isConfigured else { return }
        let before = ledger.current
        let ids = ImportOrganizer.pendingEntryIDs(in: before, batchID: batchID)
        organizer.organizingBatchID = batchID; organizer.errors[batchID] = nil
        defer { organizer.organizingBatchID = nil }
        do {
            let organizer = ImportOrganizer(snapshotForNextRequest: {
                await MainActor.run { self.ledger.current }
            }) { snapshot in
                let redactor = Redactor(ledger: snapshot)
                return try await MainActor.run {
                    guard !self.ledger.locked || self.organizer.continuesInBackground,
                          let transport = self.assistantTransport(for: snapshot, feature: .importClassification, reportingLedgerChanges: true, preparedRedactor: redactor) else {
                        throw YubaiError.invalid(ImportOrganizer.ledgerChangedMessage)
                    }
                    return transport
                }
            }
            let result = try await organizer.organize(ledger: before, entryIDs: ids, checkpoint: { result, completedIDs, snapshot in
                try await self.checkpointImportOrganization(result, completedIDs: completedIDs, snapshot: snapshot, batchID: batchID)
            }, activity: { event in
                await MainActor.run { self.organizer.execution?.requestActivity(event) }
            }, controller: self.organizer.execution?.requestController ?? ImportRequestController())
            if let failure = result.failedChunks?.first {
                self.organizer.errors[batchID] = failure.reason
                navigation.toast = nil
                return
            }
            if self.organizer.organizingPendingImports, self.ledger.organizingBatchIDs.contains(where: { self.organizer.errors[$0] != nil }) { return }
            let skipped = ledger.current.imports.first { $0.id == batchID }?.organization?.skipped ?? []
            navigation.toast = skipped.isEmpty ? "导入整理完成" : "整理完成；" + skipped.joined(separator: "；")
        } catch is CancellationError { }
        catch {
            if !Task.isCancelled {
                organizer.errors[batchID] = ImportOrganizer.incompleteReason(error)
                organizer.execution?.aborted = true
            }
        }
    }
    /// Only this parent's completion loop calls here, so checkpoints serialize.
    /// Manual edits can run while preparation/storage await; CAS and the local
    /// revision then rebase only this reply, preserving those edits.
    private func checkpointImportOrganization(_ result: ImportOrganization, completedIDs: [UUID], snapshot: Ledger, batchID: UUID) async throws -> Ledger {
        while true {
            try Task.checkCancellation()
            guard organizer.execution != nil, !ledger.locked || organizer.continuesInBackground,
                  ledger.loadFailure == nil, sync.syncChoice == nil, !sync.switchingLedgerLocation, !sync.choosingSyncVersion,
                  ledger.preferences.isAIEnabled(for: .importClassification) else { throw ImportOrganizer.Failure.ledgerChanged }
            await flushPersistence()
            try Task.checkCancellation()
            let before = ledger.current, revision = ledger.ledgerRevision, repository = sync.localRepository
            let diskRevision = try await ledger.ledgerWriter.submit(invalidatingOnFailure: false) { repository.revision }.value
            let location = sync.ledgerLocation, batches = ledger.organizingBatchIDs
            let preparation = Task.detached(priority: .userInitiated) {
                try Task.checkCancellation()
                let prepared = try result.preparingCheckpoint(entryIDs: completedIDs, snapshot: snapshot, current: before, batchID: batchID)
                try Task.checkCancellation()
                let derived = LedgerDerivedSnapshot(prepared.ledger, organizingBatchIDs: batches)
                return (ledger: prepared.ledger, pending: PendingImportOrganization(in: prepared.ledger),
                        salary: SalaryDetection.candidate(in: prepared.ledger), day: Dates.day(derived.at), derived: derived)
            }
            let prepared = try await withTaskCancellationHandler { try await preparation.value } onCancel: { preparation.cancel() }
            try Task.checkCancellation()
            guard ledger.ledgerRevision == revision, sync.ledgerLocation == location else { continue }
            let write = ledger.ledgerWriter.submit(invalidatingOnFailure: false) {
                try repository.save(prepared.ledger, reason: "导入整理", requiringUnchanged: true,
                                    preservingRecovery: false, expectedRevision: diskRevision, markingPendingSync: location == .iCloud)
            }
            let saved: Ledger
            do { saved = try await write.value }
            catch {
                if ledger.ledgerRevision != revision, error is LedgerSyncError { continue }
                throw error
            }
            // A successful atomic write is always published, even if Stop arrived
            // during that write. If a manual write won instead, rebase and retry.
            guard ledger.ledgerRevision == revision, sync.ledgerLocation == location else { continue }
            publishOrganizationCheckpoint(saved, pending: prepared.pending, salary: prepared.salary, day: prepared.day, derived: prepared.derived)
            if location == .iCloud {
                sync.pendingUpload = saved; sync.pendingUploadPreservingRecovery = false
                Task { await synchronizeLedger() }
            }
            let progress = ImportOrganizationProgress(completed: (organizer.progress?.completed ?? 0) + completedIDs.count,
                                                      total: organizer.progress?.total ?? completedIDs.count)
            organizer.progress = progress; organizer.execution?.update(progress)
            return ledger.current
        }
    }
    func answerImportQuestion(_ question: ImportQuestion, batchID: UUID, option: Int) {
        guard let change = question.answer(option, in: ledger.current) else { return }
        let before = ledger.current
        apply(change, label: "回答整理问题") { ledger in
            if let i = ledger.imports.firstIndex(where: { $0.id == batchID }) {
                ledger.imports[i].organization?.questions.removeAll { $0.id == question.id }
            }
            for i in ledger.cards.indices where ledger.cards[i].importQuestion?.id == question.id { ledger.cards[i].dismissedAt = Dates.now }
            ImportOrganization.recordUndo(batchID: batchID, before: before, in: &ledger)
        }
    }
    func describeImportQuestion(_ question: ImportQuestion, batchID: UUID, text: String) {
        update("回答整理问题") { try question.describe(text, batchID: batchID, in: &$0) }
    }
    @discardableResult func applyUnsortedGroup(questionID: UUID, groupID: String, use: UnsortedUse,
                                               category: String?, otherAccount: UUID?, entryIDs: Set<UUID>? = nil,
                                               purpose: String? = nil, quickSort: Bool = false,
                                               subcategory: String? = nil, addition: CategoryAddition? = nil) -> Bool {
        guard let snapshot = ledger.unsortedGroups(questionID: questionID) else { return false }
        let change: ChangeSet?
        if let addition {
            do {
                var prepared = ledger.current; try addition.apply(to: &prepared)
                var cache = UnsortedGroupsCache()
                change = cache.changeSet(groupID: groupID, questionID: questionID, use: use,
                                         category: category, otherAccount: otherAccount, entryIDs: entryIDs,
                                         purpose: purpose, revision: ledger.ledgerRevision, in: prepared)
            } catch { self.navigation.error = error.localizedDescription; return false }
        } else {
            change = ledger.unsortedChangeSet(questionID: questionID, groupID: groupID, use: use,
                                       category: category, otherAccount: otherAccount, entryIDs: entryIDs, purpose: purpose)
        }
        guard let change else { return false }
        let before = ledger.current
        let choice = category.map { CategoryAssignment(category: $0, subcategory: subcategory) }
        let saved = saveUnsorted(change, choice: choice, addition: addition, silently: quickSort) { ledger in
            ImportOrganization.recordUndo(batchID: snapshot.batchID, before: before, in: &ledger)
        }
        if saved, quickSort, let group = snapshot.groupsByID[groupID] {
            let count = Set(change.items.flatMap(\.entryIDs)).count
            showUnsortedUndo(questionID: questionID, groups: [group], change: change, before: before,
                             label: "已整理 \(count.formatted()) 笔")
        }
        return saved
    }
    @discardableResult func applyUnsortedGroups(questionID: UUID, groupIDs: Set<String>, use: UnsortedUse,
                                                category: String?, otherAccount: UUID?, subcategory: String? = nil,
                                                addition: CategoryAddition? = nil) -> Bool {
        guard let snapshot = ledger.unsortedGroups(questionID: questionID) else { return false }
        let change: ChangeSet?
        if let addition {
            do {
                var prepared = ledger.current; try addition.apply(to: &prepared)
                var cache = UnsortedGroupsCache()
                change = cache.changeSet(groupIDs: groupIDs, questionID: questionID, use: use,
                                         category: category, otherAccount: otherAccount, revision: ledger.ledgerRevision, in: prepared)
            } catch { self.navigation.error = error.localizedDescription; return false }
        } else {
            change = ledger.unsortedChangeSet(questionID: questionID, groupIDs: groupIDs, use: use,
                                       category: category, otherAccount: otherAccount)
        }
        guard let change else { return false }
        let groups = snapshot.groups.filter { groupIDs.contains($0.id) }
        let before = ledger.current
        let choice = category.map { CategoryAssignment(category: $0, subcategory: subcategory) }
        let saved = saveUnsorted(change, choice: choice, addition: addition, silently: true) { ledger in
            ImportOrganization.recordUndo(batchID: snapshot.batchID, before: before, in: &ledger)
        }
        if saved {
            let count = Set(change.items.flatMap(\.entryIDs)).count
            showUnsortedUndo(questionID: questionID, groups: groups, change: change, before: before,
                             label: "已整理 \(count.formatted()) 笔")
        }
        return saved
    }
    /// The addition, ChangeSet, explicit small-item choice and import undo are
    /// persisted once. ChangeSet.apply remains shared with the other branches.
    private func saveUnsorted(_ change: ChangeSet, choice: CategoryAssignment?, addition: CategoryAddition?,
                              silently: Bool, finishing: @escaping (inout Ledger) throws -> Void) -> Bool {
        let ids = Set(change.items.flatMap(\.entryIDs))
        let finish: (inout Ledger) throws -> Void = { ledger in
            if let choice { try CategoryModel.confirm(choice, entryIDs: ids, includingParty: true, in: &ledger) }
            try finishing(&ledger)
        }
        if let addition {
            guard addition.assignment == choice else { return false }
            return update("整理", entryMotion: !silently, showToast: !silently) { ledger in
                try addition.apply(to: &ledger)
                _ = try change.apply(to: &ledger)
                try finish(&ledger)
            }
        }
        return apply(change, label: "整理", silently: silently, finishing: finish)
    }
    private func showUnsortedUndo(questionID: UUID, groups: [UnsortedPartyGroup], change: ChangeSet, before: Ledger, label: String) {
        cancelEntrySaveMotion(); navigation.toast = nil
        navigation.unsortedUndo = UnsortedUndoNotice(questionID: questionID, groupIDs: groups.map(\.id), label: label,
                                          recovery: UnsortedGroupsUndo(before: before, after: ledger.current,
                                                                      entryIDs: Set(change.items.flatMap(\.entryIDs))))
    }
    @discardableResult func undoUnsorted(_ noticeID: UUID) -> Bool {
        guard let notice = navigation.unsortedUndo, notice.id == noticeID else { return false }
        guard update("撤销", recordUndo: false, entryMotion: false, showToast: false, { notice.recovery.restore(in: &$0) }) else { return false }
        cancelEntrySaveMotion(); navigation.toast = nil; navigation.unsortedUndo = nil; ledger.clearUndo()
        navigation.unsortedUndoRestoration = UnsortedUndoRestoration(questionID: notice.questionID, groupIDs: notice.groupIDs)
        entry.undoTrigger &+= 1
        return true
    }
    func undoImport(_ batchID: UUID) {
        if update("整批撤销", preservingUpdatedAt: true, entryMotion: false, { ledger in BillImporter.undo(batchID: batchID, in: &ledger) }) { cancelEntrySaveMotion(); entry.undoTrigger &+= 1 }
    }
}

@MainActor extension AppStore {
    func refreshButler() async {
        guard !ledger.locked, ledger.loadFailure == nil, organizer.organizingBatchID == nil, !organizer.organizingPendingImports else { return }
        do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
        guard !Task.isCancelled else { return }
        // Pending imports pause automatic cloud work, while local cards still refresh.
        await classifySubcategoriesIfDue()
        await reflectMemoriesIfDue()
        guard !Task.isCancelled, !ledger.locked, organizer.organizingBatchID == nil else { return }
        let before = ledger.current; let now = Dates.now
        let detection = Task.detached(priority: .utility) {
            var candidates = ButlerCards.detect(before, now: now)
            if let letter = WeeklyLetter.candidate(before, now: now) { candidates.append(letter) }
            return (candidates, PendingImportOrganization(in: before))
        }
        let (candidates, _) = await withTaskCancellationHandler {
            await detection.value
        } onCancel: { detection.cancel() }
        guard !Task.isCancelled, ledger.current == before, !ledger.locked, organizer.organizingBatchID == nil, !candidates.isEmpty else { return }
        var next = before
        guard ButlerCards.refresh(&next, candidates: candidates, now: now) else { return }
        update("更新管家卡片", recordUndo: false) { $0.cards = next.cards }
    }
    private func classifySubcategoriesIfDue() async {
        guard !ask.reflectingMemories, ledger.pendingOrganization.batchIDs.isEmpty,
              ledger.preferences.isAIEnabled(for: .importClassification), SubcategoryBatch.isDue(ledger.current),
              !SubcategoryBatch.pending(ledger.current).isEmpty, sync.syncChoice == nil, !sync.switchingLedgerLocation, !sync.choosingSyncVersion,
              let transport = assistantTransport(for: ledger.current, feature: .importClassification) else { return }
        let before = ledger.current; let now = Dates.now
        ask.reflectingMemories = true
        defer { ask.reflectingMemories = false }
        do {
            let result = try await SubcategoryBatch.run(transport: transport, ledger: before, now: now)
            try Task.checkCancellation()
            guard ledger.current == before, !ledger.locked, ledger.preferences.isAIEnabled(for: .importClassification) else { return }
            update("归小项", recordUndo: false) { try result.apply(to: &$0, now: now) }
        } catch { /* Keep the local classification and retry the unpersisted round later. */ }
    }
    private func reflectMemoriesIfDue() async {
        guard !ask.reflectingMemories, ledger.pendingOrganization.batchIDs.isEmpty,
              sync.syncChoice == nil, !sync.switchingLedgerLocation, !sync.choosingSyncVersion,
              IntelligenceRuntime.isConfigured else { return }
        let now = Dates.now, suggestions = ledger.preferences.isAIEnabled(for: .butlerSuggestions)
        let weekly = ledger.preferences.isAIEnabled(for: .weeklyReview)
        if suggestions {
            let ended = ButlerCadence.endedSpikes(ledger.current, now: now)
            if !ended.isEmpty {
                guard update("管家回看", preservingUpdatedAt: true, recordUndo: false, entryMotion: false, showToast: false, {
                    ButlerCadence.endSpikes(ended, in: &$0)
                }) else { return }
            }
        }
        let triggers = ButlerCadence.due(ledger.current, now: now, suggestions: suggestions).filter { $0 != .weekly || weekly || suggestions }
        guard !triggers.isEmpty, assistantTransport(for: ledger.current, feature: suggestions ? .butlerSuggestions : .weeklyReview) != nil else { return }
        ask.reflectingMemories = true
        defer { ask.reflectingMemories = false }
        // The attempt is saved even on failure; repeated opens cannot re-send it.
        // Keeping the content timestamp prevents this bookkeeping save from
        // cancelling ButlerRefreshTask, whose identity includes updatedAt.
        guard update("管家回看", preservingUpdatedAt: true, recordUndo: false, entryMotion: false, showToast: false, {
            ButlerCadence.recordAttempt(triggers, in: &$0, now: now)
        }) else { return }
        let before = ledger.current
        guard let transport = assistantTransport(for: before, feature: suggestions ? .butlerSuggestions : .weeklyReview) else { return }
        do {
            let result: MemoryReflectionResult?
            let proposed: [ButlerSuggestion]
            if triggers.contains(.weekly) && weekly {
                result = try await MemoryReflection.run(ledger: before, transport: transport, now: now, includeButler: suggestions)
                proposed = []
            } else {
                result = nil
                proposed = try await ButlerIntelligence.run(ledger: before, transport: transport, now: now)
            }
            try Task.checkCancellation()
            guard ledger.current == before, !ledger.locked, organizer.organizingBatchID == nil, ledger.loadFailure == nil,
                  sync.syncChoice == nil, !sync.switchingLedgerLocation, !sync.choosingSyncVersion else { return }
            update("每周来信", recordUndo: false, reportError: false, entryMotion: false, showToast: false) {
                if let result { try result.apply(to: &$0, now: now) }
                ButlerIntelligence.enqueue(proposed, in: &$0, now: now)
            }
        } catch { /* Keep code-only cards and the persisted cadence after a failed reply. */ }
    }
    @discardableResult func dismissCard(_ id: UUID) -> Bool {
        guard ledger.current.cards.contains(where: { $0.id == id && $0.dismissedAt == nil }) else { return false }
        let saved = update("收起管家卡片", showToast: false) { ledger in
            if let i = ledger.cards.firstIndex(where: { $0.id == id }) { ledger.cards[i].dismissedAt = Dates.now }
        }
        if saved { navigation.toast = "收起了" }
        return saved
    }
    @discardableResult func muteCard(_ id: UUID) -> Bool {
        guard ledger.current.cards.contains(where: { $0.id == id && $0.dismissedAt == nil }) else { return false }
        let saved = update("以后不再提这个话题", showToast: false) { ButlerCards.mute(id, in: &$0, now: Dates.now) }
        if saved { navigation.toast = "以后不提这类了" }
        return saved
    }
    @discardableResult func cardFeedback(_ value: CardFeedback, id: UUID) -> Bool {
        guard let card = ledger.current.cards.first(where: { $0.id == id && $0.dismissedAt == nil && $0.feedback == nil }) else { return false }
        let answer = value == .worth ? (card.evidence.count > 1 ? "都值得" : "值得") : "有点后悔"
        let saved = update("记下你点过的提醒", showToast: false) { ButlerCards.feedback(value, cardID: id, in: &$0, now: Dates.now) }
        if saved { navigation.toast = "记下了：" + answer }
        return saved
    }
    @discardableResult func answerWishFollowUp(_ wishID: UUID, choice: FollowUpChoice, text: String) -> Bool {
        let saved = update("记下一个月的感受", showToast: false) {
            try Wishlist.answerFollowUp(wishID, choice: choice, text: text, in: &$0, now: Dates.now)
        }
        if saved { navigation.toast = "记下了：" + choice.rawValue }
        return saved
    }
    @discardableResult func dismissWishFollowUp(_ wishID: UUID, mute: Bool = false) -> Bool {
        let key = "follow:\(wishID)"
        if let card = ledger.current.cards.first(where: { $0.dedupeKey == key }) {
            return mute ? muteCard(card.id) : dismissCard(card.id)
        }
        // A due wish may be opened before the normal reminder refresh finishes.
        // Materialize and close its reminder in one undoable save in that case.
        let saved = update(mute ? "以后不再提这个话题" : "收起管家卡片", showToast: false) { ledger in
            _ = ButlerCards.refresh(&ledger, now: Dates.now)
            guard let i = ledger.cards.firstIndex(where: { $0.dedupeKey == key }) else { return }
            if mute { ButlerCards.mute(ledger.cards[i].id, in: &ledger, now: Dates.now) }
            else { ledger.cards[i].dismissedAt = Dates.now }
        }
        if saved { navigation.toast = mute ? "以后不提这类了" : "收起了" }
        return saved
    }
}
