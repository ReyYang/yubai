import XCTest
@testable import YubaiCore

/// 设置首页 rows, built from a snapshot of plain values. Expected text is spelled out, not recomputed.
final class SettingsEntriesTests: XCTestCase {
    private func home(_ change: (inout SettingsHome.Input) -> Void = { _ in }) -> [SettingsSection] {
        var input = SettingsHome.Input(
            cycleDay: 10, savingTarget: 150_000, floorAmount: nil, monthlyFixed: 23_800, expenseCategoryCount: 14,
            activeAccountCount: 2, quickCaptureRecent: 3, cloudAIAvailable: false, memoryCount: 4, wishCount: 1,
            noticeCount: 0, lockName: "面容 ID 解锁", iCloudAvailable: false,
            appearance: "system", lastBackupAt: nil, lastImportAt: nil, storageSize: "12 MB", hideAmounts: false)
        change(&input)
        return SettingsHome.entries(input)
    }
    private func row(_ id: String, in sections: [SettingsSection]) -> SettingsEntry? {
        sections.flatMap(\.rows).first { $0.id == id }
    }
    private func value(_ id: String, in sections: [SettingsSection]) -> String? { row(id, in: sections)?.value }
    private func date(_ text: String) -> Date { Dates.parse(text + " 12:00:00")! }
    private func batch(_ day: String, undone: String? = nil) -> ImportBatch {
        var batch = ImportBatch(filename: day + ".csv", importedCount: 1, duplicateCount: 0, skippedCount: 0)
        batch.importedAt = date(day); batch.undoneAt = undone.map(date)
        return batch
    }

    func testOrderIdsTitlesAndIcons() {
        let sections = home { $0.iCloudAvailable = true }
        XCTAssertEqual(sections.map(\.id), ["money", "ledger", "capture", "yubai", "device", "data"])
        XCTAssertEqual(sections.map { $0.rows.map(\.id) }, [
            ["settingsCycle", "settingsSaving", "settingsFloor"],
            ["settingsRecurring", "openCategories", "settingsAccounts"],
            ["openQuickCapture"],
            ["openIntelligencePrivacy", "openMemories", "openWishesHub", "openNoticeSettings"],
            ["settingsLock", "settingsICloud", "settingsAppearance"],
            ["openBackup", "openImportHistory", "settingsExport", "openStorage"],
        ])
        XCTAssertEqual(sections.flatMap(\.rows).map(\.title), ["周期起始日", "先攒", "想一直留着", "固定收支", "分类", "账户", "快速记账",
                                                             "余白的 AI", "余白记得的", "心愿与回顾", "通知", "面容 ID 解锁", "iCloud 同步", "外观",
                                                             "备份与恢复", "导入记录", "导出账单", "存储空间"])
        XCTAssertEqual(sections.flatMap(\.rows).map(\.icon), [.cycle, .saveFirst, .floor, .subscription, .categories, .account, .quickCapture,
                                                            .ai, .memory, .heart, .bell, .lock, .cloud, .appearance,
                                                            .backup, .imports, .export, .storage])
        XCTAssertEqual(sections.flatMap(\.rows).filter { $0.tint == .brand }.map(\.id),
                       ["settingsCycle", "settingsSaving", "settingsFloor", "openQuickCapture"])
    }

    func testValues() {
        let sections = home()
        XCTAssertEqual(value("settingsCycle", in: sections), "每月 10 日")
        XCTAssertEqual(value("settingsSaving", in: sections), "1,500.00")
        XCTAssertEqual(value("settingsFloor", in: sections), "未设")
        XCTAssertEqual(value("settingsRecurring", in: sections), "每月 238.00")
        XCTAssertEqual(value("openCategories", in: sections), "14 个")
        XCTAssertEqual(value("settingsAccounts", in: sections), "2 个")
        XCTAssertEqual(value("openQuickCapture", in: sections), "近 7 天 3 笔")
        XCTAssertEqual(value("openIntelligencePrivacy", in: sections), "未开")
        XCTAssertEqual(value("openMemories", in: sections), "4 条")
        XCTAssertEqual(value("openWishesHub", in: sections), "1 件心愿")
        XCTAssertEqual(value("openNoticeSettings", in: sections), "0 项")
        XCTAssertEqual(value("settingsAppearance", in: sections), "跟随系统")
        XCTAssertEqual(value("openBackup", in: sections), "未备份")
        XCTAssertEqual(value("openImportHistory", in: sections), "")
        XCTAssertEqual(value("settingsExport", in: sections), "CSV")
        XCTAssertEqual(value("openStorage", in: sections), "12 MB")
    }

    func testEveryAction() {
        let rows = home { $0.iCloudAvailable = true }.flatMap(\.rows)
        let actions = Dictionary(uniqueKeysWithValues: rows.compactMap { row in row.action.map { (row.id, $0) } })
        XCTAssertEqual(actions, [
            "settingsCycle": .sheet(.cycle), "settingsSaving": .sheet(.saving), "settingsFloor": .sheet(.floor),
            "settingsRecurring": .route(.recurring), "openCategories": .route(.categories), "settingsAccounts": .route(.accounts),
            "openQuickCapture": .route(.quickCapture), "openIntelligencePrivacy": .route(.aiSettings), "openMemories": .route(.memories),
            "openWishesHub": .route(.wishesHub), "openNoticeSettings": .route(.notices), "settingsAppearance": .sheet(.appearance),
            "openBackup": .route(.backup), "openImportHistory": .route(.importHistory), "settingsExport": .sheet(.export),
            "openStorage": .route(.storage),
        ])
        // Switches carry no action and no position: the page reads both live.
        XCTAssertEqual(rows.filter { $0.toggle != nil }.map(\.id), ["settingsLock", "settingsICloud"])
        XCTAssertEqual(row("settingsLock", in: home())?.accessory, .toggle(.lock))
        XCTAssertEqual(row("settingsICloud", in: home { $0.iCloudAvailable = true })?.accessory, .toggle(.iCloud))
    }

    func testICloudRowOnlyWhenAvailable() {
        XCTAssertNil(row("settingsICloud", in: home()))
        XCTAssertEqual(home()[4].rows.map(\.id), ["settingsLock", "settingsAppearance"])
        XCTAssertEqual(home { $0.iCloudAvailable = true }[4].rows.map(\.id), ["settingsLock", "settingsICloud", "settingsAppearance"])
    }

    func testNegativeAmountsUseTypographicMinus() {
        let sections = home { $0.monthlyFixed = -2_000; $0.savingTarget = -150_000; $0.floorAmount = -1 }
        XCTAssertEqual(value("settingsRecurring", in: sections), "每月 −20.00")
        XCTAssertEqual(value("settingsSaving", in: sections), "−1,500.00")
        XCTAssertEqual(value("settingsFloor", in: sections), "−0.01")
        XCTAssertEqual(SettingsFormat.money(-2_000, hidden: false), "\u{2212}20.00")
    }

    func testHiddenAmountsMaskEveryAmount() {
        let sections = home { $0.hideAmounts = true; $0.floorAmount = 500_000 }
        XCTAssertEqual(value("settingsSaving", in: sections), "••••")
        XCTAssertEqual(value("settingsFloor", in: sections), "••••")
        XCTAssertEqual(value("settingsRecurring", in: sections), "每月 ••••")
        // Counts are not amounts.
        XCTAssertEqual(value("settingsAccounts", in: sections), "2 个")
        XCTAssertEqual(value("settingsFloor", in: home { $0.floorAmount = 500_000 }), "5,000.00")
    }

    func testHiddenAmountsStillSayUnsetFloor() {
        XCTAssertEqual(value("settingsFloor", in: home { $0.hideAmounts = true; $0.floorAmount = nil }), "未设")
    }

    func testEmptyLedgerAndUnknownValues() {
        let sections = home {
            $0.activeAccountCount = 0; $0.expenseCategoryCount = 0; $0.quickCaptureRecent = 0
            $0.lastImportAt = nil; $0.storageSize = nil; $0.memoryCount = 0; $0.wishCount = 0; $0.savingTarget = 0
        }
        XCTAssertEqual(value("settingsAccounts", in: sections), "0 个")
        XCTAssertEqual(value("openCategories", in: sections), "0 个")
        XCTAssertEqual(value("openQuickCapture", in: sections), "近 7 天 0 笔")
        XCTAssertEqual(value("openImportHistory", in: sections), "")
        XCTAssertEqual(value("openStorage", in: sections), "")
        XCTAssertEqual(value("openMemories", in: sections), "0 条")
        XCTAssertEqual(value("openWishesHub", in: sections), "0 件心愿")
        XCTAssertEqual(value("settingsSaving", in: sections), "0.00")
    }

    func testDatesAndChoices() {
        let sections = home {
            $0.lastBackupAt = date("2026-11-03"); $0.lastImportAt = date("2026-10-21")
            $0.cycleDay = CycleStart.lastDay; $0.appearance = "dark"; $0.cloudAIAvailable = true
            $0.noticeCount = 1; $0.lockName = "触控 ID 解锁"
        }
        XCTAssertEqual(value("openBackup", in: sections), "11.03")
        XCTAssertEqual(value("openImportHistory", in: sections), "10.21")
        XCTAssertEqual(value("settingsCycle", in: sections), "每月最后一天")
        XCTAssertEqual(value("settingsAppearance", in: sections), "深色")
        XCTAssertEqual(value("settingsAppearance", in: home { $0.appearance = "light" }), "浅色")
        XCTAssertEqual(value("openIntelligencePrivacy", in: sections), "DeepSeek")
        XCTAssertEqual(value("openNoticeSettings", in: sections), "1 项")
        XCTAssertEqual(row("settingsLock", in: sections)?.title, "触控 ID 解锁")
    }

    func testLargeNumbersAreGroupedInFull() {
        let sections = home {
            $0.savingTarget = Money.limit; $0.monthlyFixed = 1_234_567_890
            $0.activeAccountCount = 12_345; $0.quickCaptureRecent = 98_765; $0.memoryCount = 1_000_000
        }
        XCTAssertEqual(value("settingsSaving", in: sections), "99,999,999,999.99")
        XCTAssertEqual(value("settingsRecurring", in: sections), "每月 12,345,678.90")
        XCTAssertEqual(value("settingsAccounts", in: sections), "12,345 个")
        XCTAssertEqual(value("openQuickCapture", in: sections), "近 7 天 98,765 笔")
        XCTAssertEqual(value("openMemories", in: sections), "1,000,000 条")
    }

    func testLastImportIsTheLatestNotUndone() {
        let imports = [batch("2026-09-15"), batch("2026-11-20", undone: "2026-11-21"), batch("2026-10-30"), batch("2026-10-02")]
        XCTAssertEqual(SettingsHome.lastImport(in: imports), date("2026-10-30"))
        XCTAssertNil(SettingsHome.lastImport(in: [batch("2026-11-20", undone: "2026-11-21")]))
        XCTAssertNil(SettingsHome.lastImport(in: []))
    }
}
