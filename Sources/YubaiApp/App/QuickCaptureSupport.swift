import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
import Photos
#endif

struct QuickEntryPrefill {
    var category: String?; var amount: Int64?; var purpose: String?
    var screenshot: Data? = nil
    var nature: Nature? = nil
    var subcategory: String? = nil
    var accountID: UUID? = nil
    var otherAccountID: UUID? = nil
    var intoFixedSavings = false
    /// 「从存着的钱出」：存钱页和问余白的「从存着的钱买」带过来，记一笔里直接选中。
    var fromReserve = false
    /// 补记某一天；`nil` 为今天。
    var date: Date? = nil
    /// 退款冲的那笔支出；只在 `nature == .refund` 时生效。
    var relatedEntryID: UUID? = nil
    var copiedEntry: Entry? = nil

    init(category: String?, amount: Int64?, purpose: String?, screenshot: Data? = nil, nature: Nature? = nil,
         subcategory: String? = nil, accountID: UUID? = nil, otherAccountID: UUID? = nil, intoFixedSavings: Bool = false,
         fromReserve: Bool = false, date: Date? = nil, relatedEntryID: UUID? = nil) {
        self.category = category; self.amount = amount; self.purpose = purpose; self.screenshot = screenshot
        self.nature = nature; self.subcategory = subcategory; self.accountID = accountID; self.otherAccountID = otherAccountID
        self.intoFixedSavings = intoFixedSavings; self.fromReserve = fromReserve; self.date = date; self.relatedEntryID = relatedEntryID
    }

    /// The sheet shows 从 → 到, so a stored bill is read back in money-flow order (`Entry.directionalRoute`).
    init(copying entry: Entry, date: Date, keepLink: Bool = false) {
        let route = entry.directionalRoute
        self.init(category: entry.category, amount: entry.amount, purpose: entry.displayTitle,
                  nature: entry.nature, subcategory: entry.subcategory, accountID: route.from, otherAccountID: route.to,
                  intoFixedSavings: entry.intoFixedSavings, fromReserve: entry.fromReserve, date: date,
                  relatedEntryID: keepLink ? entry.relatedEntryID : nil)
        copiedEntry = entry
    }
}
extension AppStore {
    /// 记一笔 on a ledger with no account yet: prepare the default account first.
    func beginFirstEntry() {
        entry.homeEntrySession = navigation.destination == .ledger
        guard update("开始记账", recordUndo: false, entryMotion: false, showToast: false, {
            FirstUse.prepareForEntry(&$0, now: Dates.now)
        }) else { return }
        openEntrySheet()
    }
    /// Opens what a shortcut, deep link or button asks for, over whatever is showing. Under the lock or while
    /// loading it waits (`queuedCapture`). A draft page with changes asks first (`ActiveDraftGuard`): its 放弃改动
    /// opens `next`. Clean draft pages and the sheet on screen go first, so nothing opens underneath them.
    func requestCapture(_ next: CaptureRequest) {
        // A deep link or shortcut opening something ends picking bills.
        selection.end()
        if ledger.loadingLedger || ledger.locked { navigation.queuedCapture = next; return }
        if let owner = navigation.captureOwner() {
            navigation.captureAwaitingDiscard = PendingCapture(owner: owner, request: next)
            return
        }
        navigation.clearDrafts()
        if navigation.sheet != nil { navigation.sheet = nil }
        if ledger.accounts.isEmpty || !ledger.preferences.onboardingComplete { _ = update("开始记账", recordUndo: false, entryMotion: false, showToast: false) { FirstUse.prepareForEntry(&$0, now: Dates.now) } }
        switch next {
        case .addEntry: openEntrySheet()
        case .prefilledEntry(let prefill): openEntrySheet(prefill)
        case .ask(let text): openAsk(text, send: !text.isEmpty)
        case .fixedFlow(let planID): navigation.openDraft(.fixedFlow(FixedFlowOpening(planID: planID, store: self)))
        case .receipt(let data): navigation.openDraft(.receipt(data))
        case .editEntry(let id):
            if let entry = ledger.current.entries.first(where: { $0.id == id && $0.deletedAt == nil }) { openBillEditor(entry) }
            else { navigation.error = "找不到账单。" }
        }
    }
    func handleCaptureURL(_ url: URL) {
        if ledger.loadingLedger { navigation.pendingOpenURL = url; return }
        guard url.scheme?.lowercased() == "yubai", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        switch url.host?.lowercased() {
        case "saving", "save": openSavingPage()
        case "add":
            let amount = value("amount").flatMap { try? Money.parse($0) }.flatMap { $0 > 0 ? $0 : nil }
            requestCapture(.prefilledEntry(QuickEntryPrefill(category: value("category"), amount: amount, purpose: value("purpose"))))
        case "ask": requestCapture(.ask(""))
        case "capture": requestCapture(.receipt(nil))
        case "entry": if let id = value("id").flatMap(UUID.init(uuidString:)) { requestCapture(.editEntry(id)) }
        default: break
        }
    }
    /// App Intents 只在 App target 执行，和界面共用 MainActor、AppStore 及持久化／冲突检查。
    /// 返回时这笔已写到磁盘：「已记下」和通知只在落盘成功后才说；写盘失败（账本退回磁盘上的版本）就报错。
    @discardableResult func captureUpdate<T>(_ reason: String, _ operation: (inout Ledger) throws -> T) async throws -> T {
        guard !sync.syncBusy, sync.syncChoice == nil, !sync.switchingLedgerLocation, !sync.choosingSyncVersion else { throw YubaiError.invalid("账本正在同步，请稍后再记。") }
        var result: T?; var failure: Error?
        let epoch = ledger.persistenceEpoch
        let saved = update(reason, recordUndo: false, reportError: false, entryMotion: false, allowLockedCapture: true) { ledger in
            do { result = try operation(&ledger) } catch { failure = error; throw error }
        }
        if let failure { throw failure }
        guard saved, let result, await persistenceSucceeded(since: epoch) else { throw YubaiError.invalid("这次没有保存，请打开余白核对账本。") }
        return result
    }
}

#if os(iOS)
#endif

extension QuickEntryPrefill {
    init(entry: Entry) {
        intoFixedSavings = entry.intoFixedSavings
        category = entry.category; amount = entry.amount; purpose = entry.purpose ?? entry.title
        let route = entry.directionalRoute
        nature = entry.nature; subcategory = entry.subcategory; accountID = route.from; otherAccountID = route.to
    }
}

#if os(iOS)
@MainActor final class HomeActionDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: session.configuration.name, sessionRole: session.role)
        configuration.delegateClass = HomeActionSceneDelegate.self
        return configuration
    }
    func application(_ application: UIApplication, performActionFor shortcut: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(Self.route(shortcut))
    }
    static func route(_ shortcut: UIApplicationShortcutItem) -> Bool {
        let request: CaptureRequest
        switch shortcut.type {
        case "app.yubai.add": request = .addEntry
        case "app.yubai.capture": request = .receipt(nil)
        case "app.yubai.ask": request = .ask("")
        default: return false
        }
        AppStore.shared.requestCapture(request); return true
    }
}
@MainActor final class HomeActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        routeSavingURL(options.urlContexts)
        if let shortcut = options.shortcutItem { _ = HomeActionDelegate.route(shortcut) }
    }
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        routeSavingURL(URLContexts)
    }
    private func routeSavingURL(_ contexts: Set<UIOpenURLContext>) {
        guard let url = contexts.map(\.url).first(where: {
            $0.scheme?.lowercased() == "yubai" && ["saving", "save"].contains($0.host?.lowercased() ?? "")
        }) else { return }
        AppStore.shared.handleCaptureURL(url)
    }
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcut: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(HomeActionDelegate.route(shortcut))
    }
}
#endif
