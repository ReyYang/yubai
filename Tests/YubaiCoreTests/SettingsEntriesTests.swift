import XCTest
@testable import YubaiCore

final class SettingsEntriesTests: XCTestCase {
    private func home(_ change: (inout SettingsHome.Input) -> Void = { _ in }) -> [SettingsSection] {
        var input = SettingsHome.Input(
            cycleDay: 10, savingTarget: 150_000, floorAmount: nil, monthlyFixed: 23_800, expenseCategoryCount: 14,
            activeAccountCount: 2, quickCaptureRecent: 3, cloudAIAvailable: false, memoryCount: 4, wishCount: 1,
            noticeCount: 0, lockName: "面容 ID 解锁", lockEnabled: false, iCloudAvailable: false, iCloudOn: false,
            appearance: "system", lastBackupAt: nil, lastImportAt: nil, storageSize: "12 MB", hideAmounts: false)
        change(&input)
        return SettingsHome.entries(input)
    }
    private func row(_ id: String, in sections: [SettingsSection]) -> SettingsEntry? {
        sections.flatMap(\.rows).first { $0.id == id }
    }
    private func date(_ text: String) -> Date { Dates.parse(text + " 12:00:00")! }

    // MARK: 设置首页

    func testHomeOrderIdsAndCards() {
        let sections = home()
        XCTAssertEqual(sections.map(\.id), ["money", "ledger", "capture", "yubai", "device", "data"])
        XCTAssertEqual(sections.map { $0.rows.map(\.id) }, [
            ["settingsCycle", "settingsSaving", "settingsFloor"],
            ["settingsRecurring", "openCategories", "settingsAccounts"],
            ["openQuickCapture"],
            ["openIntelligencePrivacy", "openMemories", "openWishesHub", "openNoticeSettings"],
            ["settingsLock", "settingsAppearance"],
            ["openBackup", "openImportHistory", "settingsExport", "openStorage"],
        ])
        XCTAssertEqual(sections.flatMap(\.rows).map(\.title), ["周期起始日", "先攒", "底线存款", "固定收支", "分类", "账户", "快速记账",
                                                             "余白的 AI", "余白记得的", "心愿与回顾", "通知", "面容 ID 解锁", "外观",
                                                             "备份与恢复", "导入记录", "导出账单", "存储空间"])
        let ids = sections.flatMap(\.rows).map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testHomeValues() {
        let sections = home()
        XCTAssertEqual(row("settingsCycle", in: sections)?.value, "每月 10 日")
        XCTAssertEqual(row("settingsSaving", in: sections)?.value, Money.text(150_000, currency: false))
        XCTAssertEqual(row("settingsFloor", in: sections)?.value, "未设")
        XCTAssertEqual(row("settingsRecurring", in: sections)?.value, "每月 " + Money.text(23_800, currency: false))
        XCTAssertEqual(row("openCategories", in: sections)?.value, "14 个")
        XCTAssertEqual(row("settingsAccounts", in: sections)?.value, "2 个")
        XCTAssertEqual(row("openQuickCapture", in: sections)?.value, "近 7 天 3 笔")
        XCTAssertEqual(row("openIntelligencePrivacy", in: sections)?.value, "未开")
        XCTAssertEqual(row("openMemories", in: sections)?.value, "4 条")
        XCTAssertEqual(row("openWishesHub", in: sections)?.value, "1 件心愿")
        XCTAssertEqual(row("openNoticeSettings", in: sections)?.value, "0 项")
        XCTAssertEqual(row("settingsAppearance", in: sections)?.value, "跟随系统")
        XCTAssertEqual(row("openBackup", in: sections)?.value, "未备份")
        XCTAssertEqual(row("settingsExport", in: sections)?.value, "CSV")
        XCTAssertEqual(row("openStorage", in: sections)?.value, "12 MB")
        XCTAssertEqual(row("settingsLock", in: sections)?.accessory, .toggle(false))
        XCTAssertEqual(sections.flatMap(\.rows).filter { $0.tint == .brand }.map(\.id),
                       ["settingsCycle", "settingsSaving", "settingsFloor", "openQuickCapture"])
    }

    func testHomeEveryAction() {
        let actions = Dictionary(uniqueKeysWithValues: home { $0.iCloudAvailable = true }.flatMap(\.rows).map { ($0.id, $0.action) })
        XCTAssertEqual(actions, [
            "settingsCycle": .sheet(.cycle), "settingsSaving": .sheet(.saving), "settingsFloor": .sheet(.floor),
            "settingsRecurring": .route(.recurring), "openCategories": .route(.categories), "settingsAccounts": .route(.accounts),
            "openQuickCapture": .route(.quickCapture), "openIntelligencePrivacy": .route(.aiSettings), "openMemories": .route(.memories),
            "openWishesHub": .route(.wishesHub), "openNoticeSettings": .route(.notices), "settingsLock": .toggle(.lock),
            "settingsICloud": .toggle(.iCloud), "settingsAppearance": .sheet(.appearance), "openBackup": .route(.backup),
            "openImportHistory": .route(.importHistory), "settingsExport": .sheet(.export), "openStorage": .route(.storage),
        ])
    }

    func testICloudRowOnlyWhenAvailable() {
        XCTAssertNil(row("settingsICloud", in: home()))
        let on = home { $0.iCloudAvailable = true; $0.iCloudOn = true }
        XCTAssertEqual(on[4].rows.map(\.id), ["settingsLock", "settingsICloud", "settingsAppearance"])
        XCTAssertEqual(row("settingsICloud", in: on)?.accessory, .toggle(true))
        XCTAssertEqual(row("settingsICloud", in: home { $0.iCloudAvailable = true })?.accessory, .toggle(false))
    }

    func testHiddenAmountsMaskEveryAmount() {
        let sections = home { $0.hideAmounts = true; $0.floorAmount = 500_000 }
        XCTAssertEqual(row("settingsSaving", in: sections)?.value, "••••")
        XCTAssertEqual(row("settingsFloor", in: sections)?.value, "••••")
        XCTAssertEqual(row("settingsRecurring", in: sections)?.value, "每月 ••••")
        // Counts are not amounts.
        XCTAssertEqual(row("settingsAccounts", in: sections)?.value, "2 个")
        XCTAssertEqual(row("settingsFloor", in: home { $0.floorAmount = 500_000 })?.value, Money.text(500_000, currency: false))
    }

    func testEmptyLedgerAndUnknownValues() {
        let sections = home {
            $0.activeAccountCount = 0; $0.expenseCategoryCount = 0; $0.quickCaptureRecent = 0
            $0.lastImportAt = nil; $0.storageSize = nil; $0.memoryCount = 0; $0.wishCount = 0
        }
        XCTAssertEqual(row("settingsAccounts", in: sections)?.value, "0 个")
        XCTAssertEqual(row("openCategories", in: sections)?.value, "0 个")
        XCTAssertEqual(row("openImportHistory", in: sections)?.value, "")
        XCTAssertEqual(row("openStorage", in: sections)?.value, "")
        XCTAssertEqual(row("openWishesHub", in: sections)?.value, "0 件心愿")
    }

    func testDatesAndChoices() {
        let sections = home {
            $0.lastBackupAt = date("2026-11-03"); $0.lastImportAt = date("2026-10-21")
            $0.cycleDay = CycleStart.lastDay; $0.appearance = "dark"; $0.cloudAIAvailable = true
            $0.noticeCount = 1; $0.lockEnabled = true; $0.lockName = "触控 ID 解锁"
        }
        XCTAssertEqual(row("openBackup", in: sections)?.value, "11.03")
        XCTAssertEqual(row("openImportHistory", in: sections)?.value, "10.21")
        XCTAssertEqual(row("settingsCycle", in: sections)?.value, "每月最后一天")
        XCTAssertEqual(row("settingsAppearance", in: sections)?.value, "深色")
        XCTAssertEqual(row("settingsAppearance", in: home { $0.appearance = "light" })?.value, "浅色")
        XCTAssertEqual(row("openIntelligencePrivacy", in: sections)?.value, "DeepSeek")
        XCTAssertEqual(row("openNoticeSettings", in: sections)?.value, "1 项")
        XCTAssertEqual(row("settingsLock", in: sections)?.title, "触控 ID 解锁")
        XCTAssertEqual(row("settingsLock", in: sections)?.accessory, .toggle(true))
    }

    func testLongValuesStayWhole() {
        let sections = home {
            $0.savingTarget = Money.limit; $0.monthlyFixed = 1_234_567_890
            $0.activeAccountCount = 12_345; $0.quickCaptureRecent = 98_765; $0.memoryCount = 1_000_000
        }
        XCTAssertEqual(row("settingsSaving", in: sections)?.value, Money.text(Money.limit, currency: false))
        XCTAssertEqual(row("settingsRecurring", in: sections)?.value, "每月 " + Money.text(1_234_567_890, currency: false))
        XCTAssertEqual(row("settingsAccounts", in: sections)?.value, "\(12_345.formatted()) 个")
        XCTAssertEqual(row("openQuickCapture", in: sections)?.value, "近 7 天 \(98_765.formatted()) 笔")
        XCTAssertEqual(row("openMemories", in: sections)?.value, "\(1_000_000.formatted()) 条")
    }

    func testLastImportSkipsUndoneBatches() {
        var ledger = Ledger()
        var first = ImportBatch(filename: "a.csv", importedCount: 1, duplicateCount: 0, skippedCount: 0)
        first.importedAt = date("2026-10-01")
        var second = ImportBatch(filename: "b.csv", importedCount: 1, duplicateCount: 0, skippedCount: 0)
        second.importedAt = date("2026-11-01")
        ledger.imports = [first, second]
        ledger.imports[1].undoneAt = date("2026-11-02")
        XCTAssertEqual(SettingsHome.Input.lastImport(in: ledger), date("2026-10-01"))
        ledger.imports[0].undoneAt = date("2026-11-02")
        XCTAssertNil(SettingsHome.Input.lastImport(in: ledger))
    }

    // MARK: 心愿与回顾

    func testWishesHubRows() {
        let sections = WishesHubEntries.entries(.init(wishCount: 3, lastLetter: date("2026-11-30"), valueCount: 7))
        XCTAssertEqual(sections.flatMap(\.rows).map(\.id), ["openWishlist", "openWeekly", "openProfile"])
        XCTAssertEqual(sections.flatMap(\.rows).map(\.value), ["3 件", "11.30", "7 条"])
        XCTAssertEqual(sections.flatMap(\.rows).map(\.action), [.route(.wishlist), .route(.weeklyLetter), .route(.profile)])
        XCTAssertEqual(WishesHubEntries.entries(.init(Ledger())).flatMap(\.rows).map(\.value), ["0 件", "", "0 条"])
    }

    // MARK: 编辑账户

    private func account(_ kind: AccountKind, hidden: Bool = false) -> [SettingsSection] {
        AccountEditEntries.entries(.init(accountID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "招行",
                                         typeTitle: "信用卡", kind: kind, creditLimit: 5_000_000, statementDay: 5, paymentDay: nil,
                                         balance: -123_456, hideAmounts: hidden))
    }

    func testAccountEditCreditCard() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let sections = account(.credit)
        XCTAssertEqual(sections.map { $0.rows.map(\.id) }, [["editAccountName", "editAccountType"],
                                                         ["editAccountLimit", "editAccountStatement", "editAccountPayment"],
                                                         ["editAccountBalance"]])
        XCTAssertEqual(sections.flatMap(\.rows).map(\.value), ["招行", "信用卡", Money.text(5_000_000, currency: false), "每月 5 日", "未设",
                                                             "\u{2212}1,234.56"])
        XCTAssertEqual(sections.flatMap(\.rows).map(\.action), [.sheet(.accountName(id)), .sheet(.accountType(id)), .sheet(.accountLimit(id)),
                                                              .sheet(.accountDay(id, statement: true)), .sheet(.accountDay(id, statement: false)),
                                                              .valueAccount(id, investment: false)])
        XCTAssertEqual(sections.flatMap(\.rows).filter(\.emphasizedValue).map(\.id), ["editAccountBalance"])
        XCTAssertEqual(sections.last?.rows.first?.title, "余额")
    }

    func testAccountEditOtherKindsAndHiddenAmounts() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let bank = account(.bank)
        XCTAssertEqual(bank.map(\.id), ["identity", "value"])
        let investment = account(.investment)
        XCTAssertEqual(investment.last?.rows.first?.title, "现值")
        XCTAssertEqual(investment.last?.rows.first?.action, .valueAccount(id, investment: true))
        let hidden = account(.credit, hidden: true)
        XCTAssertEqual(hidden.flatMap(\.rows).map(\.value), ["招行", "信用卡", "••••", "每月 5 日", "未设", "••••"])
    }
}
