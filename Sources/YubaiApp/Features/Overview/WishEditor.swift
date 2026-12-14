import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// 写一个心愿 (YHU-18 K11): a pushed page. The name takes the system keyboard; the price takes the 3×4 keypad
/// in the same bottom slot, so switching between them moves nothing.
struct WishEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var price = SlotAmount()
    @State private var pricing = false
    @FocusState private var titleFocused: Bool
    private var amount: Int64 { price.amount ?? 0 }
    var body: some View {
        Page(topPadding: YubaiSpace.space8) {
            Card(style: .list) {
                VStack(spacing: YubaiSpace.none) {
                    CardTextFieldRow(title: "名字", text: $title, identifier: "wishTitle", focus: $titleFocused, autofocus: true)
                    EntryFormDivider()
                    Button { titleFocused = false; pricing = true } label: {
                        EntryFormRow(title: "金额") {
                            Text(price.text).yubaiFont(YubaiFont.body).monospacedDigit()
                                .foregroundStyle(pricing ? YubaiColor.brandInk : YubaiColor.label)
                        }
                    }.buttonStyle(PressButtonStyle()).accessibilityIdentifier("wishAmount")
                }
            }
        }.manualSheetHeader("写一个心愿", actionTitle: "放进心愿单", enabled: amount > 0 && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            actionIdentifier: "saveWish", action: save)
            .keypadSlot(active: pricing && !titleFocused) { price.press($0) }
            .onChange(of: titleFocused) { _, focused in if focused { pricing = false } }
    }
    private func save() {
        if store.update("加入心愿单", { ledger in
            var wish = WishItem(title: title.trimmingCharacters(in: .whitespacesAndNewlines), amount: amount)
            wish.createdAt = Dates.now
            wish.coolUntil = Wishlist.cooldownUntil(amount: amount, fromPrinciples: ledger.profile.principles, now: wish.createdAt)
            ledger.wishlist.append(wish)
        }) { dismiss() }
    }
}
