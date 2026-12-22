import SwiftUI
import UniformTypeIdentifiers
import LocalAuthentication
import YubaiCore
import YubaiDesignSystem

/// 设置: five groups of rows, values live from the ledger.
struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var storageSize: String?
    @State private var unlockName = "面容 ID 解锁"
    @State private var cloudAI = false

    var body: some View {
        let _ = SettingsRenderCounts.hit("settingsBody")
        let sections = SettingsHome.entries(input)
        VStack(spacing: .zero) {
            OverviewNavigationBar(title: "设置")
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: SettingsSpec.groupGap) {
                        ForEach(sections) { section in
                            DSSettingsCard {
                                ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                                    SettingsEntryRow(row: row, first: index == 0, onLink: open, onToggle: binding)
                                }
                            }
                        }
                        Text("余白 " + SettingsDisplay.version).dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
                            .frame(maxWidth: .infinity).id("settingsEnd")
                    }
                    .padding(.horizontal, DS.Space.s16).padding(.top, DS.Space.s4).padding(.bottom, DS.Space.s28)
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("settingsScroll")
                .onAppear { if store.settingsFixture == .mainEnd { proxy.scrollTo("settingsEnd", anchor: .bottom) } }
            }
        }
        .background(DS.Color.bg.ignoresSafeArea())
        .dsEdgeSwipeBack()
        .modifier(SettingsStorageSizeTask(storageSize: $storageSize))
        .task(id: [store.ledger.preferences.cloudAIEnabled, IntelligenceRuntime.cloud.hasKeychainKey]) { cloudAI = await SettingsDisplay.cloudAIAvailable(store) }
        .onAppear { unlockName = SettingsDisplay.unlockName() }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// The values the page shows, read from the store.
    private var input: SettingsHome.Input {
        let ledger = store.ledger.current, now = store.ledger.financialNow
        let summary = store.ledger.settingsSummary
        return SettingsHome.Input(
            cycleDay: CycleStart.day(in: ledger, now: now), savingTarget: summary.savingTarget,
            monthlyFixed: summary.monthlyFixed,
            expenseCategoryCount: ledger.orderedCategories(income: false).count,
            activeAccountCount: store.ledger.current.visibleAccounts.filter { !$0.archived }.count,
            quickCaptureRecent: store.ledger.quickCaptureStats.recent, cloudAIAvailable: cloudAI,
            memoryCount: summary.memoryCount, wishCount: WishesHub.wishCount(in: ledger),
            lockName: unlockName,
            iCloudAvailable: SettingsDisplay.iCloudAvailable, appearance: store.ledger.preferences.appearance,
            lastBackupAt: store.ledger.preferences.lastBackupAt, lastImportAt: SettingsHome.lastImport(in: store.ledger.imports),
            storageSize: storageSize)
    }

    /// A link row: a sheet over the page, or a page pushed on top.
    private func open(_ action: SettingsAction) {
        switch action {
        case .sheet(let sheet): store.navigation.settingsSheet = sheet.settingsSheet
        case .route(let route): store.navigation.tabRouteRequest = route.tabRoute
        }
    }

    /// A switch's position, read from the store each time; flipping the lock asks to authenticate first.
    private func binding(_ toggle: SettingsToggle) -> Binding<Bool> {
        switch toggle {
        case .lock: Binding(get: { store.lockActive }, set: setLock)
        case .iCloud: Binding(get: { store.sync.ledgerLocation == .iCloud }, set: { on in
            Task { await store.switchLedgerLocation(to: on ? .iCloud : .local) }
        })
        }
    }

    private func setLock(_ enabled: Bool) {
        guard enabled else { store.update("关闭账本锁") { $0.preferences.lockEnabled = false }; return }
        let context = LAContext(); var failure: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &failure) else { store.navigation.error = "这台设备没有设置密码。"; return }
        Task {
            do {
                if try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "确认你可以解锁余白账本") {
                    store.update("开启账本锁") { $0.preferences.lockEnabled = true }
                }
            } catch { store.navigation.error = "没有验证，账本锁没开。" }
        }
    }
}

/// Formatting for settings values. Calculations live in YubaiCore.
@MainActor enum SettingsDisplay {
    static var iCloudAvailable: Bool {
        #if YUBAI_ICLOUD
        true
        #else
        false
        #endif
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    /// What a keypad sheet starts from.
    static func inputMoney(_ cents: Int64) -> String { Money.text(cents, currency: false) }
    /// A keypad box: 「¥」 and what is typed.
    static func typed(_ text: String) -> String { "¥" + text }
    /// Chips and helper numbers beside a keypad box.
    static func cny(_ cents: Int64, symbol: Bool = false) -> String {
        Money.text(cents, currency: symbol).replacingOccurrences(of: "-", with: "−")
    }
    static func cnySigned(_ cents: Int64) -> String {
        (cents < 0 ? "−" : cents > 0 ? "+" : "") + cny(abs(cents), symbol: true)
    }

    static func monthDay(_ date: Date) -> String { SettingsFormat.monthDay(date) }

    static func range(_ start: Date, _ end: Date) -> String { monthDay(start) + " – " + monthDay(end) }


    static func reviewTime(_ time: WeeklyReviewTime) -> String {
        "周" + ["一", "二", "三", "四", "五", "六", "日"][max(0, min(6, time.weekday - 1))] + " " + String(format: "%02d:%02d", time.hour, time.minute)
    }

    static func storage(_ bytes: Int64) -> String {
        let megabytes = Double(max(0, bytes)) / 1_000_000
        return megabytes >= 1000 ? StorageSize.text(bytes) : String(format: "%.0f MB", megabytes)
    }

    static func unlockName() -> String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "面容 ID 解锁"
        case .touchID: return "触控 ID 解锁"
        default: return "密码解锁"
        }
    }

    /// The cloud model state, read through the router; no request is sent.
    static func cloudAIAvailable(_ store: AppStore) async -> Bool {
        let preferences = store.ledger.preferences
        if let fixture = store.settingsFixture {
            let router = ModelRouter.configured(preferences: preferences, feature: .answers,
                                                keyStore: APIKeyStore(storage: FixtureKeyStorage(key: fixture.apiKey)), environment: [:])
            return await router.availability() == .available
        }
        return await Task.detached(priority: .utility) {
            await ModelRouter.configured(preferences: preferences, feature: .answers).availability() == .available
        }.value
    }
}

/// An in-memory key for fixtures; never touches the Keychain.
struct FixtureKeyStorage: APIKeyStorage {
    let key: String?
    func read() throws -> String? { key }
    func write(_ key: String) throws {}
    func delete() throws {}
}

private struct SettingsStorageSizeTask: ViewModifier {
    @Environment(AppStore.self) private var store
    @Binding var storageSize: String?
    func body(content: Content) -> some View {
        content.task(id: store.ledger.current.updatedAt) {
            let repository = store.sync.localRepository
            if let fixture = store.settingsFixture { storageSize = SettingsDisplay.storage(fixture.storageBytes); return }
            do { storageSize = SettingsDisplay.storage(try await Task.detached(priority: .utility) { try repository.storageUsage() }.value.totalBytes) }
            catch { storageSize = nil }
        }
    }
}

extension UTType { static let yubaiBackup = UTType(exportedAs: "app.yubai.backup", conformingTo: .data) }
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .json, .yubaiBackup, .commaSeparatedText] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var password = ""; @State private var restorePassword = ""; @State private var exportDocument = ExportDocument()
    @State private var exporting = false; @State private var importing = false; @State private var exportName = ""
    @State private var pendingRestore: Ledger?; @State private var restoreData: Data?; @State private var busy = false; @State private var message: String?
    @State private var exportedLedgerID: UUID?; @State private var exportedAt: Date?
    @State private var encryptedRestore = false
    @State private var exportExpanded = false
    #if DEBUG && targetEnvironment(simulator)
    @State private var backupFileCount = 0
    #endif
    @State private var csvExport = false
    @State private var choosingBackupFolder = false
    @State private var backupFolderLedgerID: UUID?
    private struct BackupHeader: Decodable { let format: String; let version: Int; let encrypted: Bool }
    @FocusState private var passwordFocus: Bool
    /// The weekly backup's own password (`AutoBackupPassword`): whether one is saved on this phone, and the one being typed.
    @State private var autoPasswordSaved: Bool?
    @State private var settingAutoPassword = false
    @State private var autoPassword = ""
    @FocusState private var autoPasswordFocus: Bool
    private var weeklyOn: Bool { store.ledger.preferences.weeklyAutoBackup == true }
    /// Turning the weekly backup on asks for its password first; one left on from before without a password asks too.
    private var showsAutoPassword: Bool { settingAutoPassword || (weeklyOn && autoPasswordSaved == false) }
    var body: some View {
        Page(spacing: YubaiSpace.gapSection) {
            lastBackup
            if busy { ProgressView("正在本机处理…") }
            if let message { Text(message).yubaiFont(YubaiFont.callout).textSelection(.enabled) }
            Card(style: .list) {
                VStack(spacing: YubaiSpace.none) {
                    if store.ledger.preferences.lastBackupAt != nil {
                        Button { exportExpanded.toggle() } label: { backupRow("备份到文件", detail: "存到「文件」或隔空投送") }.accessibilityIdentifier("backupToFile")
                        EntryFormDivider()
                    }
                    Button { passwordFocus = false; importing = true } label: { backupRow("从备份恢复", detail: nil) }.disabled(busy).accessibilityIdentifier("restoreFromBackup")
                    EntryFormDivider()
                    Button(action: exportCSV) { backupRow("导出成表格", detail: "CSV") }.disabled(busy).accessibilityIdentifier("exportEntriesCSV")
                }
            }
            if exportExpanded { exportSection }
            if encryptedRestore { restoreSection }
            Card(style: .list) { weeklyBackupToggle }
            if showsAutoPassword { autoPasswordSection }
            if let pendingRestore { restorePreview(pendingRestore) }
            Card(style: .list) {
                VStack(spacing: YubaiSpace.none) {
                    NavigationLink { RecentlyDeletedView() } label: { SettingsRow(title: "最近删除", detail: "\(store.ledger.settingsSummary.recentlyDeletedCount.formatted()) 笔") }.accessibilityIdentifier("recentlyDeleted")
                    EntryFormDivider()
                    NavigationLink { RecoveryVersionsView() } label: { SettingsRow(title: "恢复版本") }.accessibilityIdentifier("openRecoveryVersions")
                    EntryFormDivider()
                    NavigationLink { Form { LedgerSyncSection() }.editorForm().navigationTitle("账本位置").yubaiNavigation() } label: { SettingsRow(title: "账本位置") }.accessibilityIdentifier("openLedgerLocation")
                }
            }
            EraseAllDataButton()
        }.buttonStyle(PressButtonStyle()).navigationTitle("备份与恢复").yubaiNavigation()
            .manualSheetHeader("备份与恢复", cancelTitle: "关闭", showsAction: false).accessibilityIdentifier("backupPage")
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: csvExport ? .commaSeparatedText : .yubaiBackup, defaultFilename: exportName) { result in
                switch result {
                case .success:
                    message = "已保存"
                    if !csvExport, let exportedLedgerID, let exportedAt {
                        store.recordSuccessfulBackup(of: exportedLedgerID, at: exportedAt)
                    }
                case .failure(let error): message = error.localizedDescription
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.yubaiBackup, .json, .data]) { result in do { let url = try result.get(); Task { await acceptBackup(url) } } catch { message = error.localizedDescription } }
            .task { await store.configureSync() }
            .onAppear { if let url = store.navigation.importedURL, url.pathExtension.lowercased() == "yubaibackup" { store.navigation.importedURL = nil; Task { await acceptBackup(url) } } }
    }
    func acceptBackup(_ url: URL) async {
        pendingRestore = nil; restoreData = nil; restorePassword = ""; encryptedRestore = false; message = nil; busy = true
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= LedgerCodec.backupCapacity else { throw YubaiError.invalid("备份文件过大。") }
                let data = try Data(contentsOf: url)
                let header = try? JSONDecoder().decode(BackupHeader.self, from: data)
                return (data, header?.format == "yubai-backup" && header?.version == 1 && header?.encrypted == true)
            }.value
            restoreData = result.0; busy = false
            if result.1 { encryptedRestore = true; passwordFocus = true }
            else { readBackup() }
        } catch { message = error.localizedDescription; busy = false }
    }
    func exportBackup() {
        passwordFocus = false
        let ledger = store.ledger.current; let password = password; busy = true; message = nil
        csvExport = false; exportedLedgerID = ledger.id; exportedAt = Dates.now
        Task { do { let data = try await Task.detached { try Backup.export(ledger, password: password) }.value; exportDocument = ExportDocument(data: data); exportName = "余白备份-" + Dates.text(Dates.now) + ".yubaibackup"; exporting = true; busy = false } catch { message = error.localizedDescription; busy = false } }
    }
    private func exportCSV() {
        passwordFocus = false
        let ledger = store.ledger.current
        busy = true; message = nil; csvExport = true; exportedLedgerID = nil; exportedAt = nil
        Task { @MainActor in
            let data = await Task.detached(priority: .userInitiated) { LedgerBackup.entriesCSV(ledger) }.value
            exportDocument = ExportDocument(data: data)
            exportName = "余白账目-" + Dates.text(Dates.now) + ".csv"
            busy = false; exporting = true
        }
    }
    private var weeklyBackupToggle: some View {
        Toggle("每周自动备份一次", isOn: Binding(get: { weeklyOn || settingAutoPassword }, set: { enabled in
            if !enabled {
                settingAutoPassword = false; autoPassword = ""
                if weeklyOn { store.update("保存备份偏好", entryMotion: false, showToast: false) { $0.preferences.weeklyAutoBackup = nil } }
                // Off means no weekly backup to encrypt: the password leaves the Keychain too.
                let ledgerID = store.ledger.current.id
                Task { await WeeklyBackupAccess.forgetPassword(for: ledgerID); autoPasswordSaved = false }
            } else if autoPasswordSaved != true {
                settingAutoPassword = true
            } else {
                enableWeeklyBackup()
            }
        })).yubaiFont(YubaiFont.row).tint(YubaiColor.toggleOn).frame(minHeight: YubaiSize.rowDouble)
            .accessibilityIdentifier("weeklyAutoBackup")
            .task(id: store.ledger.current.id) {
                autoPasswordSaved = (try? await WeeklyBackupAccess.password(for: store.ledger.current.id)) != nil
            }
            .onAppear {
                if store.ledger.preferences.weeklyAutoBackup == true && !WeeklyBackupAccess.shared.hasFolder(for: store.ledger.current.id) {
                    backupFolderLedgerID = store.ledger.current.id; choosingBackupFolder = true
                }
            }
            .fileImporter(isPresented: $choosingBackupFolder, allowedContentTypes: [.folder]) { result in
                Task {
                    do {
                        let folder = try result.get(), ledgerID = store.ledger.current.id
                        guard backupFolderLedgerID == ledgerID else { return }
                        try await WeeklyBackupAccess.shared.remember(folder, for: ledgerID)
                        guard store.ledger.current.id == ledgerID else { return }
                        if store.update("保存备份偏好", entryMotion: false, showToast: false, { $0.preferences.weeklyAutoBackup = true }) { store.runAutomaticBackupIfDue() }
                    } catch {
                        if (error as NSError).code != NSUserCancelledError { message = error.localizedDescription }
                    }
                }
            }
    }
    private func enableWeeklyBackup() {
        if WeeklyBackupAccess.shared.hasFolder(for: store.ledger.current.id) {
            if weeklyOn { store.runAutomaticBackupIfDue() }
            else if store.update("保存备份偏好", entryMotion: false, showToast: false, { $0.preferences.weeklyAutoBackup = true }) { store.runAutomaticBackupIfDue() }
        } else {
            backupFolderLedgerID = store.ledger.current.id; choosingBackupFolder = true
        }
    }
    private var autoPasswordSection: some View {
        VStack(spacing: YubaiSpace.gapGroup) {
            Card(style: .list) {
                CardTextFieldRow(title: "备份密码", text: $autoPassword, identifier: "autoBackupPassword", hidesValue: true,
                                 focus: $autoPasswordFocus, autofocus: true,
                                 error: !autoPassword.isEmpty && !AutoBackupPassword.isValid(autoPassword) ? "密码至少 8 位" : nil)
            }
            Button("用这个密码每周备份", action: saveAutoPassword).buttonStyle(PrimaryButtonStyle())
                .disabled(busy || !AutoBackupPassword.isValid(autoPassword)).accessibilityIdentifier("saveAutoBackupPassword")
        }
    }
    /// Saved to this phone's Keychain for the weekly backup; restoring one anywhere asks for the same password.
    private func saveAutoPassword() {
        autoPasswordFocus = false
        let password = autoPassword, ledgerID = store.ledger.current.id
        busy = true; message = nil
        Task { @MainActor in
            do {
                try await WeeklyBackupAccess.savePassword(password, for: ledgerID)
                autoPassword = ""; autoPasswordSaved = true; settingAutoPassword = false; busy = false
                if store.ledger.current.id == ledgerID { enableWeeklyBackup() }
            } catch { message = error.localizedDescription; busy = false }
        }
    }
    func readBackup() {
        passwordFocus = false
        guard let restoreData else { return }; let password = restorePassword; busy = true; pendingRestore = nil; message = nil
        Task { do { let restored = try await Task.detached { try Backup.restore(restoreData, password: password) }.value; pendingRestore = restored; busy = false } catch { message = error.localizedDescription; busy = false } }
    }

    private var exportSection: some View {
        VStack(spacing: YubaiSpace.gapGroup) {
            Card(style: .list) {
                CardTextFieldRow(title: "备份密码", text: $password, identifier: "backupPassword", hidesValue: true,
                                 focus: $passwordFocus, autofocus: true, error: !password.isEmpty && password.count < 8 ? "密码至少 8 位" : nil)
            }
            Button("导出完整备份", action: exportBackup).buttonStyle(PrimaryButtonStyle()).disabled(busy || password.count < 8)
                .accessibilityIdentifier("exportEncryptedBackup")
        }
    }
    private var restoreSection: some View {
        VStack(spacing: YubaiSpace.gapGroup) {
            Card(style: .list) {
                CardTextFieldRow(title: "备份密码", text: $restorePassword, identifier: "restorePassword", hidesValue: true, focus: $passwordFocus, autofocus: true)
                    .accessibilityHint("填写创建这份加密备份时使用的密码")
            }
            Button("读取备份", action: readBackup).buttonStyle(PrimaryButtonStyle()).disabled(busy || restorePassword.isEmpty).accessibilityIdentifier("readBackupFile")
        }
    }
    /// 已恢复 only once the restored ledger is on disk (`AppStore.restoreBackup`).
    private func confirmRestore(_ ledger: Ledger) {
        busy = true; message = nil
        Task { @MainActor in
            switch await store.restoreBackup(ledger) {
            case .restored:
                pendingRestore = nil; restoreData = nil; encryptedRestore = false; restorePassword = ""; message = "已恢复"
            case .failed(let reason): message = reason
            case .notNow: message = "账本正在保存，请稍后再恢复。"
            }
            busy = false
        }
    }
    private func restorePreview(_ ledger: Ledger) -> some View {
        Card {
            VStack(alignment: .leading, spacing: YubaiSpace.gapGroup) {
                Text("已验证的备份").yubaiFont(YubaiFont.navTitle)
                Text("\(ledger.visibleAccounts.count.formatted()) 个账户 · \(ledger.activeEntries.count.formatted()) 笔有效记录 · \(ledger.attachments.count.formatted()) 份附件")
                Text("最后修改：\(Dates.text(ledger.updatedAt, time: true))").yubaiFont(YubaiFont.caption)
                Button("确认恢复这份账本") { confirmRestore(ledger) }
                    .buttonStyle(PrimaryButtonStyle()).disabled(busy).accessibilityIdentifier("confirmBackupRestore")
                Button("取消恢复") { pendingRestore = nil; restoreData = nil; encryptedRestore = false; restorePassword = "" }.buttonStyle(SecondaryButtonStyle())
            }
        }.accessibilityIdentifier("validatedBackupPreview")
    }
    private var lastBackup: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space4) {
            if let date = store.ledger.preferences.lastBackupAt {
                Text("上次备份").yubaiFont(YubaiFont.callout).foregroundStyle(YubaiColor.labelSecondary)
                let days = max(0, Dates.calendar.dateComponents([.day], from: Dates.day(date), to: Dates.day(Dates.now)).day ?? 0)
                let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: YubaiSpace.space4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: YubaiSpace.space8))
                layout {
                    Text(FixedFlowPresentation.monthDay(date)).yubaiFont(YubaiFont.amountLarge)
                    Text(days == 0 ? "今天" : "\(days) 天前").yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary)
                }
            } else { EmptyState(.export, "还没备份过", action: "备份到文件", actionIdentifier: "backupToFile", onAction: { exportExpanded.toggle() }) }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .contain).accessibilityIdentifier("lastBackup")
            #if DEBUG && targetEnvironment(simulator)
            .uiTestAccessibilityValue("files=\(backupFileCount);csv=\(csvExport && exportDocument.data.starts(with: [0xEF, 0xBB, 0xBF]) ? 1 : 0)")
            #endif
    }
    private func backupRow(_ title: String, detail: String?) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: YubaiSpace.space4)) : AnyLayout(HStackLayout(spacing: YubaiSpace.gapGroup))
        return layout {
            Text(title).yubaiFont(YubaiFont.row).foregroundStyle(YubaiColor.label)
            if !textSize.isAccessibilitySize { Spacer(minLength: YubaiSpace.space8) }
            if let detail { Text(detail).yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary) }
            DSIconView(icon: .chevron, size: YubaiFont.meta.size, color: YubaiColor.labelSecondary)
        }.frame(minHeight: YubaiSize.rowDouble).contentShape(Rectangle())
    }
}

struct ImportHistoryView: View {
    @Environment(AppStore.self) private var store
    @State private var undoBatch: ImportBatch?
    @State private var document = ExportDocument()
    @State private var exporting = false
    @State private var filename = ""
    var body: some View {
        Page {
            DSSettingsCard {
                Button { store.navigation.sheet = .imports } label: {
                    HStack(spacing: DS.Space.s12) {
                        DSIconView(icon: .inbox, size: DS.Size.icon, color: DS.Color.accentInk)
                        Text("导入账单").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.accentInk).dsFillWidth()
                    }.frame(minHeight: SettingsSpec.row).contentShape(Rectangle())
                }.dsPressStyle().accessibilityIdentifier("importBills")
            }
            // Past imports below the way in; nothing is drawn before the first one.
            if !store.ledger.imports.isEmpty { CardRows(Array(store.ledger.imports.reversed())) { batch in
                VStack(alignment: .leading, spacing: YubaiSpace.space8) {
                    NavigationLink {
                        ImportResultPage(batchID: batch.id, hasNext: false, next: {}, restart: { store.navigation.sheet = .imports })
                            .navigationTitle("导入结果").yubaiNavigation()
                    } label: { Text(batch.filename).yubaiFont(YubaiFont.rowTitle).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, minHeight: YubaiSize.tapMin, alignment: .leading) }
                        .disabled(batch.undoneAt != nil).accessibilityIdentifier("openImportBatch_" + batch.id.uuidString)
                    Text("\(Dates.text(batch.importedAt, time: true)) · \(batch.importedCount.formatted()) 笔" + (batch.undoneAt == nil ? "" : " · 已撤销"))
                        .yubaiFont(YubaiFont.meta).foregroundStyle(YubaiColor.labelSecondary)
                    if batch.undoneAt == nil {
                        Button("整批撤销") { undoBatch = batch }
                            .disabled(store.organizer.organizingBatchID != nil).frame(minHeight: YubaiSize.tapMin).accessibilityIdentifier("undoImportBatch")
                    }
                    if let attachment = store.ledger.current.attachments.first(where: { $0.id == batch.attachmentID }) {
                        Button("导出原文件") {
                            let repository = store.sync.localRepository, id = attachment.id
                            Task {
                                do {
                                    let data = try await Task.detached(priority: .userInitiated) { try repository.attachmentData(id) }.value
                                    document = ExportDocument(data: data); filename = attachment.name; exporting = true
                                } catch { store.navigation.error = error.localizedDescription }
                            }
                        }
                            .frame(minHeight: YubaiSize.tapMin).accessibilityIdentifier("exportImportOriginal_" + batch.id.uuidString)
                    }
                }.buttonStyle(.borderless).padding(.vertical, YubaiSpace.space8)
            } }
        }.navigationTitle("导入账单").yubaiNavigation().accessibilityIdentifier("importHistoryPage")
            .dsDrawerSheet(item: $undoBatch, style: .fitted) { batch in
                ConfirmationSheet(title: "撤销这批 \(batch.importedCount.formatted()) 笔？", consequence: "整理产生的关联和安排也会还原。") {
                    Button("撤销这一批") { store.undoImport(batch.id); undoBatch = nil }.buttonStyle(DestructiveButtonStyle())
                }.environment(store)
            }
            .fileExporter(isPresented: $exporting, document: document, contentType: .data, defaultFilename: filename) { result in
                if case .failure(let error) = result { store.navigation.error = error.localizedDescription }
            }
    }
}

struct RecentlyDeletedView: View {
    @Environment(AppStore.self) private var store
    @State private var confirmingClear = false
    var body: some View {
        let rows = RecentlyDeleted.entries(in: store.ledger.current)
        Page(spacing: YubaiSpace.gapSection) {
            if rows.isEmpty { EmptyState(.delete, "最近删除里没有账目", action: "记一笔", onAction: { store.requestCapture(.addEntry) }) }
            group("今天", rows: rows.filter { Dates.calendar.isDate($0.deletedAt!, inSameDayAs: Dates.now) })
            group("更早", rows: rows.filter { !Dates.calendar.isDate($0.deletedAt!, inSameDayAs: Dates.now) })
            if !rows.isEmpty {
                Button("全部清掉") { confirmingClear = true }.buttonStyle(DestructiveButtonStyle()).accessibilityIdentifier("clearRecentlyDeleted")
            }
        }.navigationTitle("最近删除").yubaiNavigation().accessibilityIdentifier("recentlyDeletedList")
            .dsDrawerSheet(isPresented: $confirmingClear, style: .fitted) {
                ConfirmationSheet(title: "全部清掉", consequence: "全部清掉后无法放回。") {
                    Button("全部清掉") {
                        if store.update("清掉最近删除", recordUndo: false, entryMotion: false, { RecentlyDeleted.clear(in: &$0) }) { store.ledger.clearUndo(); confirmingClear = false }
                    }.buttonStyle(DestructiveButtonStyle())
                }.environment(store)
            }
    }
    @ViewBuilder private func group(_ title: String, rows: [Entry]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: YubaiSpace.space8) {
                Text(title).yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary).padding(.leading, YubaiSpace.space16)
                CardRows(rows) { entry in
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: YubaiSpace.space12) { summary(entry); Spacer(); restore(entry) }
                        VStack(alignment: .leading, spacing: YubaiSpace.space8) { summary(entry); restore(entry) }
                    }.padding(.vertical, YubaiSpace.space8)
                }
            }
        }
    }
    private func summary(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space4) {
            Text(Classification.displayCategory(entry.category) + " · " + entry.specificName()).yubaiFont(YubaiFont.row, weight: .medium).foregroundStyle(YubaiColor.labelMuted)
            Text("删于 " + deletedTime(entry.deletedAt!) + " · 原记 " + ManualBookkeeping.dayLabel(entry.date)).yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary)
            if !Dates.calendar.isDate(entry.deletedAt!, inSameDayAs: Dates.now) { Text("\(RecentlyDeleted.daysRemaining(entry)) 天后清掉").yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary) }
            Text(AmountLabel.text(entry.amount, sign: entry.nature.inflow ? .inflow : .outflow))
                .yubaiFont(YubaiFont.amountSmall).foregroundStyle(YubaiColor.labelSecondary).strikethrough()
        }
    }
    private func restore(_ entry: Entry) -> some View {
        Button {
            _ = store.update("放回去", entryMotion: false) { try RecentlyDeleted.restore(entry.id, in: &$0) }
        } label: {
            Text("放回去").yubaiFont(YubaiFont.callout).padding(.horizontal, YubaiSpace.space12).frame(minHeight: YubaiSize.chipHeight)
                .background(YubaiColor.raised, in: Capsule()).fixedSize().yubaiHitTarget()
        }.buttonStyle(PressButtonStyle()).accessibilityIdentifier("restoreDeleted_" + entry.id.uuidString)
    }
    private func deletedTime(_ date: Date) -> String {
        Dates.calendar.isDate(date, inSameDayAs: Dates.now) ? date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) : ManualBookkeeping.dayLabel(date)
    }
}
