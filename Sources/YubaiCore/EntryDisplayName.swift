import Foundation

/// What a bill is called on screen. AGENTS.md「录入的信息要看得见」: show the most specific thing the person entered —
/// their own words, else the subcategory, else the category. Where each field shows: docs/FIELD-DISPLAY.md.
extension Entry {
    /// The bill's own words: the 用途 typed, or the name its source gave (an imported merchant, a fixed flow).
    /// Nil when the stored title only repeats a category, which 记一笔 writes when 用途 is left empty.
    public var ownTitle: String? {
        if let purpose = purpose?.trimmingCharacters(in: .whitespacesAndNewlines), !purpose.isEmpty { return purpose }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty || title == category || title == subcategory || title == Classification.displayCategory(category)
            || Classification.isPending(title) || title == EntryDisplayName.transferCategory
            || (typedHere && EntryDisplayName.defaultCategoryNames.contains(title)) { return nil }
        return title
    }

    /// Recorded in the app, not named by an import or a fixed flow: only then can a default category name be a stand-in title.
    private var typedHere: Bool { batchID == nil && externalID.isEmpty && planID == nil }

    /// The subcategory as the ledger reads it now; an assignment that has none means none, not the stale stored one.
    private func currentSubcategory(_ assignment: CategoryAssignment?) -> String? {
        (assignment == nil ? subcategory : assignment?.subcategory).flatMap(EntryDisplayName.nonEmpty)
    }

    /// The name a row shows. `assignment` is the category as the ledger reads it now (`Ledger.normalizedCategory`),
    /// so a renamed subcategory shows its new name.
    /// `accountNames` lets a 转账 with no words of its own say where the money went (招行 → 支付宝).
    public func specificName(_ assignment: CategoryAssignment? = nil, accountNames: [UUID: String] = [:]) -> String {
        if let own = ownTitle { return own }
        if nature.paired {
            let route = directionalRoute
            if let from = accountNames[route.from], let to = route.to.flatMap({ accountNames[$0] }) { return from + " → " + to }
            return title
        }
        if let sub = currentSubcategory(assignment) { return sub }
        return Classification.displayCategory(assignment?.category ?? category)
    }

    /// The subcategory when the name does not already say it: a bill with its own words still shows what it was filed under.
    public func subcategoryBesideName(_ assignment: CategoryAssignment? = nil) -> String? {
        guard let own = ownTitle, !nature.paired,
              let sub = currentSubcategory(assignment), sub != own else { return nil }
        return sub
    }
}

extension Plan {
    /// Which payment of a plan with a set number of 期数 falls on `date`: 「3/12 期」.
    public func installmentText(on date: Date) -> String? {
        guard let total = installments,
              let item = schedule(through: date).last(where: { Dates.day($0.date) <= Dates.day(date) }) else { return nil }
        return "\(item.index + 1)/\(total) 期"
    }
}

enum EntryDisplayName {
    static let transferCategory = "内部移动"
    /// A purpose-less bill keeps the main category it was first saved under as its title; one recategorized before titles
    /// followed the category still holds that name. Subcategory names stay: 「打车」 says more than 「交通」.
    static let defaultCategoryNames: Set<String> = Set(Category.defaults.map(\.name))
    static func nonEmpty(_ text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }
}

extension Attachment {
    /// A photo kept by 截图记, as opposed to the statement file an import keeps.
    public var isPhoto: Bool {
        ["png", "jpg", "jpeg", "heic", "heif"].contains(URL(fileURLWithPath: name).pathExtension.lowercased())
    }

    /// The bytes, read from disk when the ledger keeps them there. Call it off the main thread.
    public func loadData() throws -> Data { try LedgerRepository.attachmentData(self) }
}

extension Ledger {
    /// The photo a bill was recorded from, if it still has one; an imported bill's statement file is not one.
    public func receiptPhoto(of entry: Entry) -> Attachment? {
        guard let id = entry.attachmentID else { return nil }
        return attachments.first { $0.id == id && $0.isPhoto }
    }
}
