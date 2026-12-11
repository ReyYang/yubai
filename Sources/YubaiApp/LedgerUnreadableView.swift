import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// 账本读不出来 (canvas C1-Restore): the reading layer's own reason, then the two ways back. 选一份恢复版本 opens
/// 恢复版本 in this entry mode; with no versions kept, 从备份恢复 is the only button.
struct LedgerUnreadableView: View {
    let reason: String
    @Environment(AppStore.self) private var store
    @State private var path: [Route] = []
    @State private var hasVersions: Bool?

    enum Route: Hashable { case versions, backup }

    var body: some View {
        NavigationStack(path: $path) {
            page
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .versions: RecoveryVersionsView()
                    // YHU-18: 从备份恢复 types a password, so it is pushed here like everywhere else.
                    case .backup: BackupView()
                    }
                }
        }
        .task {
            if let fixture = store.redrawFixture {
                hasVersions = !fixture.recoveries.isEmpty
                if fixture.isVersions { path = [.versions] }
                return
            }
            let repository = store.sync.repository
            let count = (try? await Task.detached(priority: .utility) { try repository.recoveries().count }.value) ?? 0
            hasVersions = count > 0
        }
    }

    private var page: some View {
        ZStack(alignment: .top) {
            DS.Color.bg.ignoresSafeArea()
            VStack(spacing: DS.Space.s12) {
                DS.Icon.fileDamage.view(size: RedrawSpec.restoreIcon, color: DS.Color.warn).accessibilityHidden(true)
                Text("账本读不出来").dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(Self.shownReason(reason)).dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, RedrawSpec.restoreSide)
            .padding(.top, RedrawSpec.restoreTop)
            VStack(spacing: DS.Space.s12) {
                Spacer(minLength: .zero)
                if hasVersions == true {
                    DSButton("选一份恢复版本") { path = [.versions] }.accessibilityIdentifier("openRecoveryVersions")
                    DSButton("从备份恢复", kind: .secondary) { path = [.backup] }.accessibilityIdentifier("restoreFromBackup")
                } else if hasVersions == false {
                    DSButton("从备份恢复") { path = [.backup] }.accessibilityIdentifier("restoreFromBackup")
                }
            }
            .padding(.horizontal, DS.Space.s20)
            .padding(.bottom, RedrawSpec.restoreBottom)
        }
        // Measured from the screen edges, as the canvas draws it.
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ledgerUnreadable")
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// The reading layer's reason without its old 请从备份恢复: the buttons say that now.
    static func shownReason(_ reason: String) -> String {
        reason.replacingOccurrences(of: "请从备份恢复。", with: "")
            .replacingOccurrences(of: "请从备份恢复", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
