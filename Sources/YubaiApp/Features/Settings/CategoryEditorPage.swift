import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Add or edit a category (name + 48 expense / 18 income icons) from Settings (YHU-11 #9 / 6A); a pushed page (YHU-18).
struct CategoryEditorPage: View {
    let existingName: String?
    let income: Bool
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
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
        FormPage(title: title, action: existingName == nil ? "加上" : "完成", enabled: canSave, dirty: canSave,
                 identifier: "categoryNameSheet", actionIdentifier: "categoryNameDone", save: commit) {
            VStack(spacing: DS.Space.s16) {
                displayedIcon.view(size: EntrySpec.editIcon, color: DS.Color.accentInk)
                    .frame(width: EntrySpec.editCircle, height: EntrySpec.editCircle)
                    .background(DS.Color.accentSoft, in: Circle())
                    .accessibilityHidden(true)
                DSInlineTextField(title: "名称", text: $text, autoFocus: existingName == nil, onSubmit: commit)
                    .accessibilityIdentifier("categoryName")
                CategoryIconGrid(income: income, selected: displayedIcon) { icon in
                    pickedIcon = icon
                }
                .padding(.vertical, DS.Space.s12)
                .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.m, style: .continuous))
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existingName { text = existingName }
        }
    }

    private func commit() {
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
        if ok { dismiss() }
    }
}

