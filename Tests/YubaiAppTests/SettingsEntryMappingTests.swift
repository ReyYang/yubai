import XCTest
import YubaiCore
import YubaiDesignSystem
@testable import YubaiApp

/// 设置首页: each Core icon, sheet and route lands on the design-system icon, sheet and page main showed.
@MainActor
final class SettingsEntryMappingTests: XCTestCase {
    func testEveryIcon() {
        let expected: [SettingsIcon: DS.Icon] = [
            .cycle: .cycle, .saveFirst: .saveFirst, .floor: .floor, .subscription: .subscription, .categories: .catAll,
            .account: .acctDebit, .quickCapture: .bolt, .ai: .ai, .memory: .memory, .heart: .heart, .bell: .bell,
            .lock: .lock, .cloud: .cloud, .appearance: .half, .backup: .clock, .imports: .inbox, .export: .export, .storage: .disk,
        ]
        XCTAssertEqual(Set(expected.keys), Set(SettingsIcon.allCases))
        for icon in SettingsIcon.allCases { XCTAssertEqual(icon.dsIcon, expected[icon], "\(icon)") }
    }

    func testEverySheet() {
        let expected: [SettingsAction.Sheet: SettingsSheet] = [
            .cycle: .cycle, .saving: .saving, .floor: .floor, .appearance: .appearance, .export: .export,
        ]
        XCTAssertEqual(Set(expected.keys), Set(SettingsAction.Sheet.allCases))
        for sheet in SettingsAction.Sheet.allCases { XCTAssertEqual(sheet.settingsSheet, expected[sheet], "\(sheet)") }
    }

    func testEveryRoute() {
        let expected: [SettingsAction.Route: TabRoute] = [
            .recurring: .recurring, .categories: .categorySettings, .accounts: .settingsAccounts, .quickCapture: .quickCapture,
            .aiSettings: .aiSettings, .memories: .memories, .wishesHub: .wishesHub, .notices: .notices,
            .backup: .backup, .importHistory: .importHistory, .storage: .storage,
        ]
        XCTAssertEqual(Set(expected.keys), Set(SettingsAction.Route.allCases))
        for route in SettingsAction.Route.allCases { XCTAssertEqual(route.tabRoute, expected[route], "\(route)") }
    }
}
