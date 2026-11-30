import OSLog

@MainActor public enum OverviewRenderCounts {
    #if DEBUG
    private static let enabled = ProcessInfo.processInfo.arguments.contains("-YubaiLogOverviewRenderCounts")
    private static let logger = Logger(subsystem: "app.yubai.personal", category: "OverviewRenderCounts")
    private static var counts: [String: Int] = [:]
    #endif

    public static func hit(_ part: String) {
        #if DEBUG
        guard enabled else { return }
        counts[part, default: 0] += 1
        logger.notice("\(part, privacy: .public)=\(counts[part, default: 0], privacy: .public)")
        #endif
    }
}
