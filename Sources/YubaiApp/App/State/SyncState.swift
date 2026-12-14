import Foundation
import Observation
import YubaiCore

/// 同步与存放位置：账本放在本机还是 iCloud、同步进行到哪、待上传的版本和版本冲突。
/// 只由 AppStore 的同步方法（LedgerSync.swift）改。
@MainActor @Observable final class SyncState {
    let localRepository: LedgerRepository
    let syncAllowed: Bool
    var locations: LedgerLocations
    var ledgerLocation: LedgerLocation = .local
    var repository: LedgerRepository { (try? locations.repository(for: ledgerLocation)) ?? localRepository }
    var iCloudAvailable: Bool { locations.cloud != nil }
    var syncBusy = false
    var checkingCloudAvailability = false
    var syncRefreshRequested = false
    var syncAvailabilityNeedsRefresh = false
    var switchingLedgerLocation = false
    var choosingSyncVersion = false
    var syncStatus: String?
    var syncChoice: SyncChoice?
    var pendingUpload: Ledger?
    var pendingUploadPreservingRecovery = true
    var pendingUploadRecoveryReason = "修改"
    @ObservationIgnored var syncMonitor: CloudLedgerMonitor?

    init(localRepository: LedgerRepository, syncAllowed: Bool) {
        self.localRepository = localRepository
        self.syncAllowed = syncAllowed
        locations = LedgerLocations(local: localRepository, cloudDirectory: nil)
    }
}
