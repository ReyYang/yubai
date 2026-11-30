import Foundation

/// 设置首页: six cards of rows, from a snapshot of the values they show.
public enum SettingsHome {
    /// Everything the page shows, as plain values.
    public struct Input: Equatable, Sendable {
        public var cycleDay: Int
        public var savingTarget: Int64
        public var floorAmount: Int64?
        public var monthlyFixed: Int64
        public var expenseCategoryCount: Int
        public var activeAccountCount: Int
        public var quickCaptureRecent: Int
        public var cloudAIAvailable: Bool
        public var memoryCount: Int
        public var wishCount: Int
        public var noticeCount: Int
        /// 「面容 ID 解锁」, 「触控 ID 解锁」 or 「密码解锁」, from the device.
        public var lockName: String
        public var lockEnabled: Bool
        /// The build can sync through iCloud at all.
        public var iCloudAvailable: Bool
        public var iCloudOn: Bool
        public var appearance: String
        public var lastBackupAt: Date?
        public var lastImportAt: Date?
        /// Measured off the main thread; nil until known.
        public var storageSize: String?
        public var hideAmounts: Bool

        public init(cycleDay: Int, savingTarget: Int64, floorAmount: Int64?, monthlyFixed: Int64, expenseCategoryCount: Int,
                    activeAccountCount: Int, quickCaptureRecent: Int, cloudAIAvailable: Bool, memoryCount: Int, wishCount: Int,
                    noticeCount: Int, lockName: String, lockEnabled: Bool, iCloudAvailable: Bool, iCloudOn: Bool, appearance: String,
                    lastBackupAt: Date?, lastImportAt: Date?, storageSize: String?, hideAmounts: Bool) {
            self.cycleDay = cycleDay; self.savingTarget = savingTarget; self.floorAmount = floorAmount
            self.monthlyFixed = monthlyFixed; self.expenseCategoryCount = expenseCategoryCount
            self.activeAccountCount = activeAccountCount; self.quickCaptureRecent = quickCaptureRecent
            self.cloudAIAvailable = cloudAIAvailable; self.memoryCount = memoryCount; self.wishCount = wishCount
            self.noticeCount = noticeCount; self.lockName = lockName; self.lockEnabled = lockEnabled
            self.iCloudAvailable = iCloudAvailable; self.iCloudOn = iCloudOn; self.appearance = appearance
            self.lastBackupAt = lastBackupAt; self.lastImportAt = lastImportAt
            self.storageSize = storageSize; self.hideAmounts = hideAmounts
        }

        /// The last import that has not been undone.
        public static func lastImport(in ledger: Ledger) -> Date? {
            ledger.imports.filter { $0.undoneAt == nil }.map(\.importedAt).max()
        }
    }

    public static func entries(_ input: Input) -> [SettingsSection] {
        let hidden = input.hideAmounts
        var device: [SettingsEntry] = [
            SettingsEntry(id: "settingsLock", icon: .lock, title: input.lockName, accessory: .toggle(input.lockEnabled), action: .toggle(.lock))
        ]
        if input.iCloudAvailable {
            device.append(SettingsEntry(id: "settingsICloud", icon: .cloud, title: "iCloud 同步", accessory: .toggle(input.iCloudOn), action: .toggle(.iCloud)))
        }
        device.append(SettingsEntry(id: "settingsAppearance", icon: .appearance, title: "外观",
                                  accessory: .link(SettingsFormat.appearance(input.appearance)), action: .sheet(.appearance)))
        return [
            SettingsSection(id: "money", rows: [
                SettingsEntry(id: "settingsCycle", icon: .cycle, title: "周期起始日", accessory: .link(SettingsFormat.cycleDay(input.cycleDay)),
                            tint: .brand, action: .sheet(.cycle)),
                SettingsEntry(id: "settingsSaving", icon: .saveFirst, title: "先攒", accessory: .link(SettingsFormat.money(input.savingTarget, hidden: hidden)),
                            tint: .brand, action: .sheet(.saving)),
                SettingsEntry(id: "settingsFloor", icon: .floor, title: "底线存款",
                            accessory: .link(input.floorAmount.map { SettingsFormat.money($0, hidden: hidden) } ?? "未设"),
                            tint: .brand, action: .sheet(.floor)),
            ]),
            SettingsSection(id: "ledger", rows: [
                SettingsEntry(id: "settingsRecurring", icon: .subscription, title: "固定收支",
                            accessory: .link("每月 " + SettingsFormat.money(input.monthlyFixed, hidden: hidden)), action: .route(.recurring)),
                SettingsEntry(id: "openCategories", icon: .categories, title: "分类", accessory: .link("\(input.expenseCategoryCount) 个"),
                            action: .route(.categories)),
                SettingsEntry(id: "settingsAccounts", icon: .account, title: "账户", accessory: .link("\(input.activeAccountCount.formatted()) 个"),
                            action: .route(.accounts)),
            ]),
            SettingsSection(id: "capture", rows: [
                SettingsEntry(id: "openQuickCapture", icon: .quickCapture, title: "快速记账",
                            accessory: .link("近 7 天 \(input.quickCaptureRecent.formatted()) 笔"), tint: .brand, action: .route(.quickCapture)),
            ]),
            SettingsSection(id: "yubai", rows: [
                SettingsEntry(id: "openIntelligencePrivacy", icon: .ai, title: "余白的 AI", accessory: .link(input.cloudAIAvailable ? "DeepSeek" : "未开"),
                            action: .route(.aiSettings)),
                SettingsEntry(id: "openMemories", icon: .memory, title: "余白记得的", accessory: .link("\(input.memoryCount.formatted()) 条"),
                            action: .route(.memories)),
                SettingsEntry(id: "openWishesHub", icon: .heart, title: "心愿与回顾", accessory: .link("\(input.wishCount) 件心愿"),
                            action: .route(.wishesHub)),
                SettingsEntry(id: "openNoticeSettings", icon: .bell, title: "通知", accessory: .link("\(input.noticeCount) 项"),
                            action: .route(.notices)),
            ]),
            SettingsSection(id: "device", rows: device),
            SettingsSection(id: "data", rows: [
                SettingsEntry(id: "openBackup", icon: .backup, title: "备份与恢复",
                            accessory: .link(input.lastBackupAt.map(SettingsFormat.monthDay) ?? "未备份"), action: .route(.backup)),
                SettingsEntry(id: "openImportHistory", icon: .imports, title: "导入记录",
                            accessory: .link(input.lastImportAt.map(SettingsFormat.monthDay) ?? ""), action: .route(.importHistory)),
                SettingsEntry(id: "settingsExport", icon: .export, title: "导出账单", accessory: .link("CSV"), action: .sheet(.export)),
                SettingsEntry(id: "openStorage", icon: .storage, title: "存储空间", accessory: .link(input.storageSize ?? ""), action: .route(.storage)),
            ]),
        ]
    }
}
