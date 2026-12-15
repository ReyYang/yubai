import Foundation

extension BillImporter {
    /// Unknown refers to the source account before the App assigned a fallback.
    /// Ambiguous matches are deliberately left for review. Only a match that the
    /// merchant or purpose also supports merges silently.
    public static func manualMergeCandidate(for imported: Entry, accountIsUnknown: Bool = false, in ledger: Ledger) -> Entry? {
        manualMergeCandidate(for: imported, accountIsUnknown: accountIsUnknown, among: ledger.entries, in: ledger)
    }
    static func manualMergeCandidate(for imported: Entry, accountIsUnknown: Bool, among candidates: [Entry], in ledger: Ledger) -> Entry? {
        let matches = candidates.filter { manualMatches($0, imported: imported, accountIsUnknown: accountIsUnknown, in: ledger) }
        return matches.count == 1 ? matches[0] : nil
    }
    /// The same amount on a neighbouring day, but nothing names the same merchant
    /// or purpose: it may be one payment, or two. The user decides; nothing merges.
    public static func unconfirmedManualMatch(for imported: Entry, accountIsUnknown: Bool = false, in ledger: Ledger) -> Entry? {
        unconfirmedManualMatch(for: imported, accountIsUnknown: accountIsUnknown, among: ledger.entries, in: ledger)
    }
    /// `candidates` may be any superset of the same-amount rows, such as a per-amount group.
    static func unconfirmedManualMatch(for imported: Entry, accountIsUnknown: Bool, among candidates: [Entry], in ledger: Ledger) -> Entry? {
        guard manualMergeCandidate(for: imported, accountIsUnknown: accountIsUnknown, among: candidates, in: ledger) == nil else { return nil }
        let matches = candidates.filter { manualShapeMatches($0, imported: imported, accountIsUnknown: accountIsUnknown) }
        return matches.count == 1 ? matches[0] : nil
    }
    static func manualMatches(_ manual: Entry, imported: Entry, accountIsUnknown: Bool, in ledger: Ledger) -> Bool {
        manualShapeMatches(manual, imported: imported, accountIsUnknown: accountIsUnknown) &&
            corroborates(manualEvidence(manual, in: ledger), [imported.title, imported.purpose ?? ""])
    }
    static func manualShapeMatches(_ manual: Entry, imported: Entry, accountIsUnknown: Bool) -> Bool {
        guard (1...Money.limit).contains(imported.amount), manual.deletedAt == nil, manual.recordedAt != nil, manual.batchID == nil, manual.id != imported.id,
              manual.amount == imported.amount, manual.nature.inflow == imported.nature.inflow,
              !manual.nature.paired, !imported.nature.paired, manual.relatedEntryID == nil, imported.relatedEntryID == nil,
              manual.otherAccountID == nil, imported.otherAccountID == nil, !manual.isUnitemized,
              manual.accountID == imported.accountID || accountIsUnknown else { return false }
        return dayDistance(manual.date, imported.date) <= 1
    }
    static func dayDistance(_ a: Date, _ b: Date) -> Int {
        abs(Dates.calendar.dateComponents([.day], from: Dates.day(a), to: Dates.day(b)).day ?? Int.max)
    }
    private static func manualEvidence(_ manual: Entry, in ledger: Ledger) -> [String] {
        var texts = [manual.purpose ?? "", manual.title, manual.quickCapture?.merchant ?? ""]
        if let id = manual.planID, let plan = ledger.plans.first(where: { $0.id == id }) { texts.append(plan.title) }
        return texts
    }
    /// Payment rails and generic actions name no merchant, so they prove nothing.
    private static let genericEvidence: Set<String> = [
        "财付通", "财付通支付科技有限公司", "支付宝", "微信", "微信支付", "微信零钱", "微信转账", "零钱",
        "消费", "付款", "支付", "转账", "快捷支付", "扫码付款", "商户消费", "网上支付", "银联", "账单记录", "收款", "二维码收款"
    ]
    private static func evidenceTerms(_ texts: [String]) -> [String] {
        let separators = CharacterSet(charactersIn: "·-_/|()（）[]【】,，:：;；。.!！?？\"“”'‘’\n\t ")
        return texts.flatMap { $0.components(separatedBy: separators) }
            .map { normalized($0) }.filter { $0.count >= 2 && !genericEvidence.contains($0) }
    }
    /// True when a merchant or purpose term of one side appears in the other side.
    static func corroborates(_ a: [String], _ b: [String]) -> Bool {
        // Newlines survive normalization, so neighbouring fields never glue into a false match.
        let whole = { (texts: [String]) in normalized(texts.joined(separator: "\n")) }
        let wa = whole(a), wb = whole(b)
        return evidenceTerms(a).contains { wb.contains($0) } || evidenceTerms(b).contains { wa.contains($0) }
    }
    static func mergedImport(_ imported: Entry, preserving manual: Entry, accountIsUnknown: Bool) -> Entry {
        var entry = imported
        // Keep the user's identity, so refunds, wishes and plan links stay valid.
        entry.id = manual.id; entry.recordedAt = manual.recordedAt
        entry.purpose = manual.purpose ?? manual.title
        entry.category = manual.category; entry.subcategory = manual.subcategory
        entry.subcategoryUserEdited = manual.subcategoryUserEdited
        entry.nature = manual.nature; entry.partID = manual.partID
        entry.fromReserve = manual.fromReserve; entry.intoFixedSavings = manual.intoFixedSavings
        entry.savingsSide = manual.savingsSide
        entry.pendingRecovery = manual.pendingRecovery; entry.countsFromCycleStart = manual.countsFromCycleStart
        // Split receipts already collected point at these people.
        entry.recoveryParticipants = manual.recoveryParticipants
        entry.planID = manual.planID; entry.occurrence = manual.occurrence
        entry.rentID = manual.rentID; entry.rentPeriod = manual.rentPeriod; entry.personalExpense = manual.personalExpense
        entry.quickCapture = manual.quickCapture ?? imported.quickCapture
        // The receipt photo outlives the statement; the batch keeps its own file.
        entry.attachmentID = manual.attachmentID ?? imported.attachmentID
        if let spread = manual.spreadFrom { entry.spreadFrom = Dates.day(spread) <= Dates.day(entry.date) ? spread : Dates.day(entry.date) }
        entry.userEdited = true; entry.classificationReason = manual.classificationReason
        entry.note = [manual.note, imported.note].filter { !$0.isEmpty }.joined(separator: "\n")
        if accountIsUnknown { entry.accountID = manual.accountID }
        return entry
    }
    /// Also covers callers that add an imported row before invoking autoLink.
    static func mergeAddedManualEntries(_ ids: Set<UUID>, in ledger: inout Ledger, now: Date) -> Set<UUID> {
        let imported = ledger.entries.filter { ids.contains($0.id) && $0.batchID != nil && $0.deletedAt == nil }
        let proposals = imported.compactMap { entry -> (Entry, Entry)? in
            manualMergeCandidate(for: entry, in: ledger).map { (entry, $0) }
        }
        let counts = Dictionary(grouping: proposals, by: { $0.1.id }).mapValues(\.count)
        var result = ids
        for (entry, manual) in proposals where counts[manual.id] == 1 {
            let before = ledger
            var next = ledger
            guard let index = next.entries.firstIndex(where: { $0.id == manual.id }) else { continue }
            next.entries[index] = mergedImport(entry, preserving: manual, accountIsUnknown: false)
            next.entries.removeAll { $0.id == entry.id }
            if let batch = entry.batchID { ImportOrganization.recordUndo(batchID: batch, before: before, in: &next) }
            guard (try? next.validate()) != nil else { continue }
            ledger = next; result.remove(entry.id); result.insert(manual.id)
        }
        return result
    }
}

// MARK: - Undo integrity

extension BillImporter {
    /// Field by field: where `current` still equals `reference`, take `keep`;
    /// where it moved away, the later change wins. Undo passes the pre-import
    /// original as `keep` and the import's own result as `reference`, so edits
    /// the user made after the import survive.
    static func fieldwise(keep: Entry, reference: Entry, current: Entry) -> Entry {
        guard reference != current else { return keep }
        guard keep != reference else { return current }
        guard let k = fields(keep), let r = fields(reference), let c = fields(current) else { return current }
        var result: [String: Any] = [:]
        for key in Set(k.keys).union(r.keys).union(c.keys) {
            if let value = sameField(r[key], c[key]) ? k[key] : c[key] { result[key] = value }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: result),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return current }
        return entry
    }
    private static func fields(_ entry: Entry) -> [String: Any]? {
        (try? JSONEncoder().encode(entry)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    private static func sameField(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?):
            let encode = { (value: Any) in try? JSONSerialization.data(withJSONObject: [value], options: [.sortedKeys]) }
            return encode(a) == encode(b)
        default: return false
        }
    }
    /// A pairing keeps one record and parks the other as evidence. When undo
    /// removes one side, or puts the kept side back to before the pairing,
    /// the survivor must not stay half of a vanished pair.
    static func releasePairs(removed: [Entry], restored: Set<UUID>, in ledger: inout Ledger) {
        guard !removed.isEmpty || !restored.isEmpty else { return }
        let removedIDs = Set(removed.map(\.id))
        let byID = Dictionary(ledger.entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Evidence whose kept record left or no longer holds it: it is the only record of that money again.
        for i in ledger.entries.indices where !removedIDs.contains(ledger.entries[i].id) {
            guard let target = ledger.entries[i].mergedIntoID else { continue }
            let released = removedIDs.contains(target) ||
                (restored.contains(target) && byID[target]?.otherAccountID != ledger.entries[i].accountID)
            if released { ledger.entries[i].mergedIntoID = nil; ledger.entries[i].deletedAt = nil }
        }
        // A kept record whose evidence left: back to a one-sided flow.
        let evidence = Dictionary(removed.compactMap { e in e.mergedIntoID.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })
        for i in ledger.entries.indices {
            guard let side = evidence[ledger.entries[i].id], !removedIDs.contains(ledger.entries[i].id),
                  ledger.entries[i].otherAccountID == side.accountID else { continue }
            var entry = ledger.entries[i]
            let inflow = entry.nature.inflow
            entry.nature = inflow ? .unknownIn : .unknownOut
            entry.otherAccountID = nil; entry.otherDate = nil; entry.savingsSide = nil
            if entry.category == "内部移动" { entry.category = Classification.pendingCategory; entry.subcategory = nil }
            entry.classificationReason = "配对的另一侧已撤销导入"
            ledger.entries[i] = entry
        }
    }
}
