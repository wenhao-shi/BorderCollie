// swift-tools-version: 6.2
import PackageDescription

// Match the app target's approachable concurrency and import visibility settings.
let settings: [SwiftSetting] = [
    .enableUpcomingFeature("DisableOutwardActorInference"),
    .enableUpcomingFeature("InferSendableFromCaptures"),
    .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("MemberImportVisibility")
]

let package = Package(
    name: "BorderCollieCore",
    platforms: [.macOS("26.5")],
    products: [
        .library(name: "BorderCollieQuota", targets: ["BorderCollieQuota"]),
        .library(name: "BorderCollieSessions", targets: ["BorderCollieSessions"]),
        .library(name: "BorderCollieHistory", targets: ["BorderCollieHistory"])
    ],
    targets: [
        .target(name: "BorderCollieQuota", swiftSettings: settings),
        .testTarget(
            name: "BorderCollieQuotaTests",
            dependencies: ["BorderCollieQuota"],
            swiftSettings: settings
        ),
        .target(name: "BorderCollieSessions", swiftSettings: settings),
        .testTarget(
            name: "BorderCollieSessionsTests",
            dependencies: ["BorderCollieSessions"],
            swiftSettings: settings
        ),
        .target(name: "BorderCollieHistory", swiftSettings: settings),
        .testTarget(
            name: "BorderCollieHistoryTests",
            dependencies: ["BorderCollieHistory"],
            swiftSettings: settings
        )
    ],
    swiftLanguageModes: [.v5]
)
