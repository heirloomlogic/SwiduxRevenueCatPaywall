// swift-tools-version: 6.2

import Foundation
import PackageDescription

let librarySwiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
]

let package = Package(
    name: "SwiduxRevenueCatPaywall",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
        .tvOS(.v18),
        .watchOS(.v11),
        .visionOS(.v2),
        .macCatalyst(.v18),
    ],
    products: [
        .library(name: "SwiduxRevenueCatPaywall", targets: ["SwiduxRevenueCatPaywall"]),
        .library(name: "SwiduxRevenueCatPaywallUI", targets: ["SwiduxRevenueCatPaywallUI"]),
    ],
    dependencies: [
        // TODO(3.0): switch to `from: "3.0.0"` once Swidux 3.0.0 is tagged.
        .package(url: "https://github.com/HeirloomLogic/Swidux", branch: "main"),
        // 5.109.0 is the 2.0 floor incorporating identity-race (#7758), expired-entitlement
        // observer (#7820), paywall logout crash (#7836), Customer Center Xcode 27 / iOS 18
        // crash (#7917), and PaywallView @MainActor isolation (5.108.0) fixes.
        .package(url: "https://github.com/RevenueCat/purchases-ios-spm", from: "5.109.0"),
    ],
    targets: [
        .target(
            name: "SwiduxRevenueCatPaywall",
            dependencies: [
                .product(name: "SwiduxPaywall", package: "Swidux"),
                .product(name: "RevenueCat", package: "purchases-ios-spm"),
            ],
            swiftSettings: librarySwiftSettings
        ),
        .target(
            name: "SwiduxRevenueCatPaywallUI",
            dependencies: [
                "SwiduxRevenueCatPaywall",
                .product(name: "Swidux", package: "Swidux"),
                .product(name: "SwiduxPaywall", package: "Swidux"),
                .product(name: "RevenueCat", package: "purchases-ios-spm"),
                .product(name: "RevenueCatUI", package: "purchases-ios-spm"),
            ],
            swiftSettings: librarySwiftSettings
        ),
        .testTarget(
            name: "SwiduxRevenueCatPaywallTests",
            dependencies: [
                "SwiduxRevenueCatPaywall",
                .product(name: "Swidux", package: "Swidux"),
                .product(name: "SwiduxPaywall", package: "Swidux"),
                .product(name: "RevenueCat", package: "purchases-ios-spm"),
            ]
        ),
        .testTarget(
            name: "SwiduxRevenueCatPaywallUITests",
            dependencies: [
                "SwiduxRevenueCatPaywall",
                "SwiduxRevenueCatPaywallUI",
                .product(name: "Swidux", package: "Swidux"),
                .product(name: "SwiduxPaywall", package: "Swidux"),
                .product(name: "RevenueCat", package: "purchases-ios-spm"),
                .product(name: "RevenueCatUI", package: "purchases-ios-spm"),
            ]
        ),
        .testTarget(
            name: "SwiduxRevenueCatPaywallMainActorConsumerTests",
            dependencies: [
                "SwiduxRevenueCatPaywall",
                "SwiduxRevenueCatPaywallUI",
                .product(name: "Swidux", package: "Swidux"),
                .product(name: "SwiduxPaywall", package: "Swidux"),
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)

// MARK: - Dev-only tooling
//
// Dev-only tooling (the Persnoop swift-format linter and the DocC command plugin) must not
// leak into downstream consumers' dependency graphs. A build-tool plugin attached to a
// shipping target follows that target into every consumer — as a forced "trust and enable"
// prompt in Xcode, not merely a wasted checkout. SwiftPM has no first-class dev
// dependencies, so gate them on a gitignored `.dev-tooling` sentinel, present only in this
// package's own working clone (and created as a CI step, before the first resolve).
//
// `#filePath` anchors the lookup to this manifest's directory, independent of the current
// working directory. Attaching the plugin here, after the package is constructed, keeps the
// target list above free of gating noise. Only library and test targets opt into Persnoop;
// later executable, macro, and system-library targets do not inherit it.
//
// Toggling the sentinel on an already-evaluated package requires `swift package purge-cache`:
// SwiftPM caches the evaluated manifest keyed on its source text alone, so a gate that reads
// an external file is invisible to that cache key.

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let devSentinel = packageDir.appendingPathComponent(".dev-tooling").path

if FileManager.default.fileExists(atPath: devSentinel) {
    package.dependencies += [
        // swift-docc-plugin 1.5.0
        .package(
            url: "https://github.com/apple/swift-docc-plugin",
            revision: "647c708be89f834fa6a6d4945442793a77ddf5b6"
        ),
        // Persnicket 2.2.0
        .package(
            url: "https://github.com/HeirloomLogic/Persnicket",
            revision: "06bda7e73c3e4d1358f1e612225716bfaf17cca6"
        ),
    ]
    for target in package.targets where target.type == .regular || target.type == .test {
        target.plugins = (target.plugins ?? []) + [.plugin(name: "Persnoop", package: "Persnicket")]
    }
}
