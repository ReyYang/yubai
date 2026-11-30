import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Draws one `SettingsEntry` from YubaiCore as a settings row: a link button, or a switch.
struct SettingsEntryRow: View {
    let row: SettingsEntry
    let first: Bool
    let onLink: (SettingsAction) -> Void
    /// The page's live binding for each switch, read from the store every time.
    let onToggle: (SettingsToggle) -> Binding<Bool>

    var body: some View {
        switch row.accessory {
        case .link(let value, let action):
            Button { onLink(action) } label: {
                DSSettingsRow(icon: row.icon.dsIcon, name: row.title, tint: row.tint == .brand ? DS.Color.accentInk : DS.Color.ink2,
                              accessory: .link(value), separator: !first)
            }.dsPressStyle().accessibilityIdentifier(row.id)
        case .toggle(let toggle):
            DSSettingsRow(icon: row.icon.dsIcon, name: row.title, accessory: .toggle(onToggle(toggle)), separator: !first)
                .accessibilityIdentifier(row.id)
        }
    }
}

extension SettingsIcon {
    var dsIcon: DS.Icon {
        switch self {
        case .cycle: .cycle
        case .saveFirst: .saveFirst
        case .floor: .floor
        case .subscription: .subscription
        case .categories: .catAll
        case .account: .acctDebit
        case .quickCapture: .bolt
        case .ai: .ai
        case .memory: .memory
        case .heart: .heart
        case .bell: .bell
        case .lock: .lock
        case .cloud: .cloud
        case .appearance: .half
        case .backup: .clock
        case .imports: .inbox
        case .export: .export
        case .storage: .disk
        }
    }
}

extension SettingsAction.Sheet {
    var settingsSheet: SettingsSheet {
        switch self {
        case .cycle: .cycle
        case .saving: .saving
        case .floor: .floor
        case .appearance: .appearance
        case .export: .export
        }
    }
}

extension SettingsAction.Route {
    var tabRoute: TabRoute {
        switch self {
        case .recurring: .recurring
        case .categories: .categorySettings
        case .accounts: .settingsAccounts
        case .quickCapture: .quickCapture
        case .aiSettings: .aiSettings
        case .memories: .memories
        case .wishesHub: .wishesHub
        case .notices: .notices
        case .backup: .backup
        case .importHistory: .importHistory
        case .storage: .storage
        }
    }
}
