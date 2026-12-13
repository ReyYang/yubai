#if os(iOS) && canImport(AppIntents)
import AppIntents

/// Intents here are shared by the app and the widget extension. Both declare a package that includes
/// this one, so Xcode extracts these intents' metadata into each bundle.
public struct YubaiWidgetSupportIntents: AppIntentsPackage {}

public enum CaptureDestination: String, AppEnum {
    case add, screenshot
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "快速记账入口"
    public static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.add: "记一笔", .screenshot: "截图记"]
}

/// Where a control's destination goes once the app is open. The app registers at launch; the widget
/// extension never does, because `openAppWhenRun` performs the intent in the app. A destination that
/// arrives before registration is kept and delivered on registration, so a cold launch never drops it.
@MainActor public enum CaptureControlRouter {
    private static var handler: ((CaptureDestination) -> Void)?
    private static var pending: CaptureDestination?
    public static func register(_ handle: @escaping (CaptureDestination) -> Void) {
        handler = handle
        if let destination = pending { pending = nil; handle(destination) }
    }
    static func open(_ destination: CaptureDestination) {
        if let handler { handler(destination) } else { pending = destination }
    }
}

public struct OpenCaptureControlIntent: OpenIntent {
    public static let title: LocalizedStringResource = "打开快速记账"
    public static var openAppWhenRun: Bool = true
    @Parameter(title: "入口") public var target: CaptureDestination
    public init() { target = .add }
    public init(_ destination: CaptureDestination) { target = destination }
    @MainActor public func perform() async throws -> some IntentResult {
        CaptureControlRouter.open(target)
        return .result()
    }
}
#endif
