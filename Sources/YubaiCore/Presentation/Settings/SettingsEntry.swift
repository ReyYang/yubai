import Foundation

/// One card of a settings list page.
public struct SettingsSection: Equatable, Sendable, Identifiable {
    public let id: String
    public let rows: [SettingsEntry]
    public init(id: String, rows: [SettingsEntry]) { self.id = id; self.rows = rows }
}

/// One row: what it shows and what tapping it does. The id is the row's accessibility identifier.
public struct SettingsEntry: Equatable, Sendable, Identifiable {
    public enum Accessory: Equatable, Sendable {
        /// A value and a chevron.
        case link(String)
        /// A switch in its current position.
        case toggle(Bool)
    }
    public enum Tint: Equatable, Sendable { case plain, brand }

    public let id: String
    public let icon: SettingsIcon?
    public let title: String
    public let accessory: Accessory
    public let tint: Tint
    /// The value reads as a figure in full ink (an account's balance), not a secondary detail.
    public let emphasizedValue: Bool
    public let action: SettingsAction

    public init(id: String, icon: SettingsIcon?, title: String, accessory: Accessory, tint: Tint = .plain,
                emphasizedValue: Bool = false, action: SettingsAction) {
        self.id = id; self.icon = icon; self.title = title; self.accessory = accessory
        self.tint = tint; self.emphasizedValue = emphasizedValue; self.action = action
    }

    public var value: String? { if case .link(let value) = accessory { value } else { nil } }
}

/// The glyph a settings row shows; the app draws each with its design-system icon.
public enum SettingsIcon: String, CaseIterable, Sendable {
    case cycle, saveFirst, floor, subscription, categories, account, quickCapture, ai, memory, heart, bell
    case lock, cloud, appearance, backup, imports, export, storage, mail, compass
}

/// What tapping a row asks for. The view turns each into one call on the store.
public enum SettingsAction: Hashable, Sendable {
    case sheet(Sheet)
    case route(Route)
    case toggle(Toggle)
    /// 余额 / 现值 on an account: the reconcile or valuation sheet.
    case valueAccount(UUID, investment: Bool)

    public enum Sheet: Hashable, Sendable {
        case cycle, saving, floor, appearance, export
        case accountName(UUID), accountType(UUID), accountLimit(UUID), accountDay(UUID, statement: Bool)
    }
    public enum Route: Hashable, Sendable {
        case recurring, categories, accounts, quickCapture, aiSettings, memories, wishesHub, notices
        case backup, importHistory, storage, wishlist, weeklyLetter, profile
    }
    public enum Toggle: Hashable, Sendable { case lock, iCloud }
}
