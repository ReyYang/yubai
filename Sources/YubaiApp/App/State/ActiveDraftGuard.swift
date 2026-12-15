import Foundation

/// What a shortcut, a deep link, the control centre or a button asks to open over whatever is showing.
/// Real sheets are `AppSheet`; these never are: each opens its own surface (`AppStore.requestCapture`).
enum CaptureRequest {
    case addEntry
    case editEntry(UUID)
    case prefilledEntry(QuickEntryPrefill)
    case ask(String)
    /// 加固定收支 (nil) or 改固定收支 for a plan: a pushed page.
    case fixedFlow(UUID?)
    /// 拍小票, with a photo already in hand or to take one: a pushed page.
    case receipt(Data?)
}

/// A page that holds a draft a shortcut could replace. Pushed like any other page; the route carries what the page
/// opens with, so a page on its way out never has to look itself up again.
enum DraftPage: Hashable {
    case fixedFlow(FixedFlowOpening)
    case receipt(Data?)
}

/// The draft's route: its id, which the registry knows it by, and the page.
struct DraftRoute: Hashable, Identifiable {
    let id: UUID
    let page: DraftPage
}

/// Where a draft page is pushed: on the current tab's stack, or on the stack inside a sheet (导入's 拍小票),
/// which takes the page with it when it goes.
enum DraftHost: Hashable {
    case root
    case sheet(String)
}

/// One registered draft. It holds changes a shortcut would lose only while `dirty`.
struct ActiveDraft: Equatable, Identifiable {
    let route: DraftRoute
    let host: DraftHost
    var dirty = false
    var id: UUID { route.id }
}

/// A shortcut waiting on a draft's discard confirm. Each one has its own `id` (its token): the confirm and its
/// buttons answer this request only, never one an earlier or later shortcut left.
struct PendingCapture {
    let id = UUID()
    /// The draft whose page asks: the top one with changes.
    let owner: UUID
    let request: CaptureRequest
}

/// ActiveDraftGuard: the one contract between a page holding an unsaved draft and whatever could replace it (a
/// shortcut, the 10-minute expiry, a ledger switch). A page is registered when it opens, says whether it has
/// changes, and leaves through the guard; nothing here knows which page it is, so a new form needs no change to
/// `NavigationState`. `FormPage(draft:)` does the page's side.
@MainActor protocol ActiveDraftGuard: AnyObject {
    /// Registers a draft page and pushes it on `host`.
    @discardableResult func openDraft(_ page: DraftPage, host: DraftHost) -> UUID
    func markDraft(_ id: UUID, dirty: Bool)
    /// The page went: saved, closed clean, or popped.
    func closeDraft(_ id: UUID)
    /// The draft that must ask before a shortcut replaces it: the top one with unsaved changes.
    func captureOwner() -> UUID?
    /// 放弃改动 on `owner`'s confirm, answering shortcut `token` (nil: the person's own back).
    func leaveDraft(_ owner: UUID, answering token: UUID?) -> Bool
    /// 继续编辑 answering shortcut `token`.
    func keepDraft(answering token: UUID?)
}

extension NavigationState: ActiveDraftGuard {
    @discardableResult func openDraft(_ page: DraftPage, host: DraftHost = .root) -> UUID {
        let route = DraftRoute(id: UUID(), page: page)
        drafts.append(ActiveDraft(route: route, host: host))
        if host == .root { tabRouteRequest = .draft(route) }
        return route.id
    }

    /// The page pushed on `host` now, if any.
    func draft(on host: DraftHost) -> ActiveDraft? { drafts.last { $0.host == host } }

    func markDraft(_ id: UUID, dirty: Bool) {
        guard let index = drafts.firstIndex(where: { $0.id == id }), drafts[index].dirty != dirty else { return }
        drafts[index].dirty = dirty
    }

    func closeDraft(_ id: UUID) {
        if drafts.contains(where: { $0.id == id }) { drafts.removeAll { $0.id == id } }
    }

    /// Root pages taken off a tab's stack (返回, the edge swipe) leave the registry too: only those that were on a
    /// stack before this change and are not now. Never judged against the stack as a whole: a page just opened is
    /// registered before the stack shows it, and must not be taken for one that was popped.
    func closePoppedDrafts(from before: [TabRoute], to after: [TabRoute]) {
        let popped = Self.draftIDs(in: before).subtracting(Self.draftIDs(in: after))
        if drafts.contains(where: { $0.host == .root && popped.contains($0.id) }) {
            drafts.removeAll { $0.host == .root && popped.contains($0.id) }
        }
    }

    static func draftIDs(in routes: [TabRoute]) -> Set<UUID> {
        Set(routes.compactMap { if case .draft(let route) = $0 { route.id } else { nil } })
    }

    func captureOwner() -> UUID? { drafts.last(where: \.dirty)?.id }

    /// Checks and acts in one step: false when a newer shortcut replaced `token` just before the tap, so the draft
    /// stays and asks about that one. Otherwise the draft goes now, and the shortcut that was waiting on it (a newer
    /// one included, when the confirm was the person's own) is queued: it opens at once, or after unlocking.
    func leaveDraft(_ owner: UUID, answering token: UUID?) -> Bool {
        let pending = captureAwaitingDiscard.flatMap { $0.owner == owner ? $0 : nil }
        if let token, let pending, pending.id != token { return false }
        if let pending { captureAwaitingDiscard = nil; queuedCapture = pending.request }
        closeDraft(owner)
        return true
    }

    func keepDraft(answering token: UUID?) {
        if let token, captureAwaitingDiscard?.id == token { captureAwaitingDiscard = nil }
    }

    /// After unlocking: a shortcut whose draft is still there with its changes asks again (the lock folded its
    /// confirm away); one whose draft went under the lock has already been dropped with it.
    func reissueCaptureAfterUnlock() {
        guard let pending = captureAwaitingDiscard else { return }
        captureAwaitingDiscard = captureOwner() == pending.owner ? PendingCapture(owner: pending.owner, request: pending.request) : nil
    }

    /// A ledger switch, a restore, or drafts left in the background past their lifetime: every draft goes, and the
    /// shortcut waiting on one goes with it.
    func clearDrafts() {
        captureAwaitingDiscard = nil
        if !drafts.isEmpty { drafts = [] }
    }

    /// The draft that was asking went without its 放弃改动 (expired, the ledger switched, 去设置, its sheet closed):
    /// the shortcut goes with it and is never opened unasked.
    func dropOrphanedCapture() {
        if let owner = captureAwaitingDiscard?.owner, !drafts.contains(where: { $0.id == owner }) { captureAwaitingDiscard = nil }
    }

    /// A sheet that went takes the draft pages pushed inside it.
    func dropDrafts(outside sheet: String?) {
        let gone: (ActiveDraft) -> Bool = { if case .sheet(let id) = $0.host { id != sheet } else { false } }
        if drafts.contains(where: gone) { drafts.removeAll(where: gone) }
    }
}
