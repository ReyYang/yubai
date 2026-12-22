import SwiftUI
import YubaiCore
import YubaiDesignSystem

struct EntryRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dsReduceMotion) private var reduceMotion
    @State private var highlighted = true
    var entry: Entry
    var metadata: String? = nil
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "zh_CN"); formatter.dateFormat = "M月d日"
        return formatter
    }()
    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: YubaiSpace.space8)) : AnyLayout(HStackLayout(spacing: YubaiSpace.gapGroup))
        layout {
            VStack(alignment: .leading, spacing: YubaiSpace.space4) {
                HStack(spacing: YubaiSpace.space8) {
                    Text(entry.specificName()).accessibilityIdentifier("truncatableName").yubaiFont(YubaiFont.rowTitle).foregroundStyle(YubaiColor.label).lineLimit(1).truncationMode(.tail)
                    if entry.hasNoCaptureCategory { Pill(text: "没分类", variant: .amber, height: 20, showsDot: false) }
                    if metadata != nil && entry.nature.uncertain { Pill(text: "没写用途", variant: .amber, height: 20, showsDot: false) }
                }
                Text(metadata ?? "\(dateText) · \(categoryText) · \(store.ledger.accountName(entry.accountID))")
                    .yubaiFont(YubaiFont.meta).foregroundStyle(YubaiColor.labelSecondary).lineLimit(textSize.isAccessibilitySize ? nil : 1)
                if metadata == nil && entry.nature.uncertain { Pill(text: "没写用途", variant: .amber, height: 20) }
            }
            if !textSize.isAccessibilitySize { Spacer(minLength: YubaiSpace.space8) }
            AmountLabel(cents: entry.amount, sign: entry.nature.inflow ? .inflow : .outflow)
                .layoutPriority(1)
        }.padding(.vertical, YubaiSpace.space4).frame(minHeight: YubaiSize.rowDouble).contentShape(Rectangle())
            .background(store.entry.freshEntryIDs.contains(entry.id) && highlighted ? YubaiColor.brandTint : .clear)
            .task(id: store.entry.freshEntryIDs.contains(entry.id)) {
                guard store.entry.freshEntryIDs.contains(entry.id), YubaiMotion.claim("new-row-" + entry.id.uuidString) else { highlighted = false; return }
                withAnimation(DSMotion.animation(.stateChange, reduceMotion: reduceMotion, property: .opacity)) { highlighted = false }
            }
    }
    /// The category, with the subcategory when the name does not already say it.
    private var categoryText: String {
        Classification.displayCategory(entry.category) + (entry.subcategoryBesideName().map { " · " + $0 } ?? "")
    }
    private var dateText: String {
        let calendar = Calendar.current
        if calendar.isDate(entry.date, inSameDayAs: Dates.now) { return "今天 " + entry.date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "zh_CN"))) }
        if calendar.isDate(entry.date, inSameDayAs: Dates.addDays(-1, to: Dates.now)) { return "昨天" }
        return Self.dateFormatter.string(from: entry.date)
    }
}

struct EntryLink: View {
    @Environment(AppStore.self) private var store
    let entry: Entry
    var editable = false
    var metadata: String? = nil
    var body: some View {
        if editable {
            Button { store.requestCapture(.editEntry(entry.id)) } label: {
                EntryRow(entry: entry, metadata: metadata)
            }.buttonStyle(PressButtonStyle())
        } else {
            NavigationLink {
                BillDetailRoute(entryID: entry.id)
            } label: {
                EntryRow(entry: entry)
            }.buttonStyle(PressButtonStyle())
        }
    }
}
