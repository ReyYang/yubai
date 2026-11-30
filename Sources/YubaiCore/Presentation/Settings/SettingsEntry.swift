import Foundation

/// One card of the settings list.
public struct SettingsSection: Equatable, Sendable, Identifiable {
    public let id: String
    public let rows: [SettingsEntry]
    public init(id: String, rows: [SettingsEntry]) { self.id = id; self.rows = rows }
}

/// One row: what it shows and what tapping it does. The id is the row's accessibility identifier.
public struct SettingsEntry: Equatable, Sendable, Identifiable {
    public enum Accessory: Equatable, Sendable {
        /// A value and a chevron; tapping asks for the action.
        case link(String, SettingsAction)
        /// A switch. Its position is read live by the page, never stored here.
        case toggle(SettingsToggle)
    }
    public enum Tint: Equatable, Sendable { case plain, brand }

    public let id: String
    public let icon: SettingsIcon
    public let title: String
    public let accessory: Accessory
    public let tint: Tint

    public init(id: String, icon: SettingsIcon, title: String, accessory: Accessory, tint: Tint = .plain) {
        self.id = id; self.icon = icon; self.title = title; self.accessory = accessory; self.tint = tint
    }

    public var value: String? { if case .link(let value, _) = accessory { value } else { nil } }
    public var action: SettingsAction? { if case .link(_, let action) = accessory { action } else { nil } }
    public var toggle: SettingsToggle? { if case .toggle(let toggle) = accessory { toggle } else { nil } }
}

/// The glyph a settings row shows; the app draws each with its design-system icon.
public enum SettingsIcon: String, CaseIterable, Sendable {
    case cycle, saveFirst, floor, subscription, categories, account, quickCapture, ai, memory, heart, bell
    case lock, cloud, appearance, backup, imports, export, storage
}

/// What tapping a link row asks for: a sheet over the page, or a page pushed on top.
public enum SettingsAction: Hashable, Sendable {
    case sheet(Sheet)
    case route(Route)

    public enum Sheet: Hashable, Sendable, CaseIterable { case cycle, saving, floor, appearance, export }
    public enum Route: Hashable, Sendable, CaseIterable {
        case recurring, categories, accounts, quickCapture, aiSettings, memories, wishesHub, notices
        case backup, importHistory, storage
    }
}

/// The switches on the page. The page owns each one's position and what flipping it does.
public enum SettingsToggle: Hashable, Sendable, CaseIterable { case lock, iCloud }
