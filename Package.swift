// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Yubai",
    platforms: [.macOS(.v15), .iOS(.v26)],
    products: [
        .library(name: "YubaiCore", targets: ["YubaiCore"]),
        .library(name: "CUITestWatchdog", targets: ["CUITestWatchdog"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.15.1")
    ],
    targets: [
        .target(name: "CUITestWatchdog", cSettings: [.define("DEBUG", .when(configuration: .debug))]),
        .target(name: "CArchive", linkerSettings: [.linkedLibrary("z")]),
        .target(name: "YubaiCore", dependencies: [
            "CArchive",
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
            .product(name: "_CryptoExtras", package: "swift-crypto", condition: .when(platforms: [.linux]))
        ], exclude: ["AGENTS.md"], resources: [.copy("Resources/brand-icons.json"), .copy("Resources/life-icons.json")],
        swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "YubaiCoreTests",
            dependencies: ["YubaiCore"],
            path: "Tests/YubaiCoreTests", // SampleData is a test fixture, never part of the app/core product.
            resources: [.copy("Fixtures")]
        )
    ],
    swiftLanguageModes: [.v5]
)

#if !os(Linux)
package.products.append(.library(name: "YubaiDesignSystem", targets: ["YubaiDesignSystem"]))
package.targets.append(.target(name: "YubaiDesignSystem", dependencies: ["YubaiCore"], exclude: ["AGENTS.md", "CLAUDE.md"]))
// Shared by the app and the widget extension: the snapshot bridge and the control intents. Static, so
// Xcode merges the intents' App Intents metadata into both bundles without an AppIntentsPackage.
package.products.append(.library(name: "YubaiWidgetSupport", type: .static, targets: ["YubaiWidgetSupport"]))
package.targets.append(.target(name: "YubaiWidgetSupport", dependencies: ["YubaiCore"]))
package.targets.append(.executableTarget(
    name: "YubaiApp",
    dependencies: ["YubaiCore", "YubaiDesignSystem", "YubaiWidgetSupport", "CUITestWatchdog"],
    exclude: ["Info.plist", "Assets.xcassets", "State/AGENTS.md", "State/CLAUDE.md", "PrivacyInfo.xcprivacy", "Yubai-iCloud.entitlements",
              "Yubai-AppGroup.entitlements", "Yubai-iCloud-AppGroup.entitlements"]
))
package.targets.append(.testTarget(name: "YubaiAppTests", dependencies: ["YubaiApp", "YubaiDesignSystem"]))
#endif
