// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Yubai",
    platforms: [.macOS(.v14), .iOS(.v26)],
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
        ], resources: [.copy("Resources/brand-icons.json")]),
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
package.products.append(.executable(name: "YubaiDesktop", targets: ["YubaiApp"]))
package.targets.append(.target(name: "YubaiDesignSystem", dependencies: ["YubaiCore"], exclude: ["CLAUDE.md"]))
package.targets.append(.executableTarget(
    name: "YubaiApp",
    dependencies: ["YubaiCore", "YubaiDesignSystem", "CUITestWatchdog"],
    exclude: ["Info.plist", "Assets.xcassets", "State/CLAUDE.md", "PrivacyInfo.xcprivacy", "Yubai-iCloud.entitlements",
              "Yubai-macOS.entitlements", "Yubai-macOS-iCloud.entitlements", "Yubai-AppGroup.entitlements", "Yubai-iCloud-AppGroup.entitlements"]
))
package.targets.append(.testTarget(name: "YubaiAppTests", dependencies: ["YubaiApp", "YubaiDesignSystem"]))
#endif
