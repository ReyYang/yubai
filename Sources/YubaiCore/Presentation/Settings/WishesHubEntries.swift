import Foundation

/// 心愿与回顾: one card routing to the three pages.
public enum WishesHubEntries {
    public struct Input: Equatable, Sendable {
        public var wishCount: Int
        public var lastLetter: Date?
        public var valueCount: Int
        public init(wishCount: Int, lastLetter: Date?, valueCount: Int) {
            self.wishCount = wishCount; self.lastLetter = lastLetter; self.valueCount = valueCount
        }
        public init(_ ledger: Ledger) {
            self.init(wishCount: WishesHub.wishCount(in: ledger), lastLetter: WishesHub.lastLetter(in: ledger), valueCount: WishesHub.valueCount(in: ledger))
        }
    }

    public static func entries(_ input: Input) -> [SettingsSection] {
        [SettingsSection(id: "wishes", rows: [
            SettingsEntry(id: "openWishlist", icon: .heart, title: "心愿单", accessory: .link("\(input.wishCount) 件"), action: .route(.wishlist)),
            SettingsEntry(id: "openWeekly", icon: .mail, title: "每周来信", accessory: .link(input.lastLetter.map(SettingsFormat.monthDay) ?? ""),
                        action: .route(.weeklyLetter)),
            SettingsEntry(id: "openProfile", icon: .compass, title: "消费观", accessory: .link("\(input.valueCount) 条"), action: .route(.profile)),
        ])]
    }
}
