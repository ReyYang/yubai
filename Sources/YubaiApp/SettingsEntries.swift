import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// Draws one `SettingsEntry` from YubaiCore as a settings row: a link button, or a switch.
struct SettingsEntryRow: View {
    let row: SettingsEntry
    let first: Bool
    /// The tap, with the switch's new position for toggles.
    let perform: (SettingsAction, Bool) -> Void

    var body: some View {
        switch row.accessory {
        case .link(let value):
            Button { perform(row.action, false) } label: {
                DSSettingsRow(icon: row.icon.map(\.dsIcon), name: row.title, tint: row.tint == .brand ? DS.Color.accentInk : DS.Color.ink2,
                              accessory: .link(value), separator: !first)
            }.dsPressStyle().accessibilityIdentifier(row.id)
        case .toggle(let isOn):
            DSSettingsRow(icon: row.icon.map(\.dsIcon), name: row.title,
                          accessory: .toggle(Binding(get: { isOn }, set: { perform(row.action, $0) })), separator: !first)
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
        case .mail: .mail
        case .compass: .compass
        }
    }
}

/// What each row's action asks of the store: a sheet, a pushed page or a valuation.
@MainActor enum SettingsActions {
    static func perform(_ action: SettingsAction, store: AppStore) {
        switch action {
        case .sheet(let sheet): store.navigation.settingsSheet = sheet.settingsSheet
        case .route(let route): store.navigation.tabRouteRequest = route.tabRoute
        case .valueAccount(let id, let investment): store.openAccountValuation(investment ? .invest(id) : .reconcile(id))
        case .toggle: break   // Switches are handled by their page, which owns the confirmation.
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
        case .accountName(let id): .accountName(id)
        case .accountType(let id): .accountType(id)
        case .accountLimit(let id): .accountLimit(id)
        case .accountDay(let id, let statement): .accountDay(id, statement: statement)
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
        case .wishlist: .wishlist
        case .weeklyLetter: .weekly(nil)
        case .profile: .profile
        }
    }
}
