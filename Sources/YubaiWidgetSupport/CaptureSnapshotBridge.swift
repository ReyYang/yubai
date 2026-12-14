import Foundation
import YubaiCore
#if canImport(WidgetKit)
import WidgetKit
#endif

/// 两个 target 只共享快照，扩展不持有账本，也没有写账入口。
/// App Group 开关来自宿主 Info.plist（`YubaiAppGroupIdentifier`），关掉时为空，不触碰共享容器。
public enum CaptureSnapshotBridge {
    private static var file: URL? {
        #if os(iOS)
        guard let group = QuickCaptureSharing.appGroupIdentifier(infoValue: Bundle.main.object(forInfoDictionaryKey: QuickCaptureSharing.infoKey))
        else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(QuickCaptureSharing.snapshotFileName)
        #else
        return nil
        #endif
    }
    private static let publishQueue = DispatchQueue(label: "app.yubai.capture-snapshot", qos: .utility)
    public static func publish(_ ledger: Ledger) {
        #if os(iOS)
        publishQueue.async {
            // App Group lookup can itself synchronously wait on system I/O.
            guard let file else { return }
            // 设备锁时连用途快照也移除，扩展只能显示入口。
            if ledger.preferences.lockEnabled {
                try? FileManager.default.removeItem(at: file)
            } else {
                do {
                    let bytes = try JSONEncoder().encode(QuickCaptureSnapshot(ledger: ledger))
                    try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                } catch { try? FileManager.default.removeItem(at: file) }
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }
    public static func read(now: Date = Dates.now) -> QuickCaptureSnapshot? {
        guard let file, let bytes = try? Data(contentsOf: file), let value = try? JSONDecoder().decode(QuickCaptureSnapshot.self, from: bytes),
              value.headlineTitle != nil,
              value.generatedAt <= now, Dates.calendar.isDate(value.generatedAt, inSameDayAs: now) else { return nil }
        return value
    }
    public static func addURL(category: String? = nil, amount: Int64? = nil, purpose: String? = nil) -> URL {
        var url = URLComponents(); url.scheme = "yubai"; url.host = "add"
        url.queryItems = [category.map { URLQueryItem(name: "category", value: $0) }, amount.map { URLQueryItem(name: "amount", value: Money.input($0)) }, purpose.map { URLQueryItem(name: "purpose", value: $0) }].compactMap { $0 }
        return url.url!
    }
}
