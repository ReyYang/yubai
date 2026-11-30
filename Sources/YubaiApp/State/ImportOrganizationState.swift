import Foundation
import Observation
import YubaiCore

/// 导入整理：正在整理哪些批次、进度、出错、已收起的提示，以及后台任务。
/// 只由 AppStore 的整理方法（IntelligenceRuntime.swift）改；正在整理的批次集合只存在 `LedgerState.organizingBatchIDs`（经 `AppStore.setOrganizingBatches` 改）。
@MainActor @Observable final class ImportOrganizationState {
    var organizingBatchID: UUID?
    /// Progress across all batches in the current explicit run.
    var progress: ImportOrganizationProgress?
    @ObservationIgnored var execution: ImportOrganizationExecution?
    @ObservationIgnored var preparing = false
    var continuesInBackground = false
    var organizingPendingImports = false
    @ObservationIgnored var pendingTask: Task<Void, Never>?
    @ObservationIgnored var importTask: Task<Void, Never>?
    var errors: [UUID: String] = [:]
    var hiddenSalaryKeys: Set<String> = []
    var hiddenPendingImportKeys: Set<String> = []
}
