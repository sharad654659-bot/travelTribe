// swift-tools-version: 6.1
import PackageDescription

// This package requires the iOS (or macOS 15) SDK because it imports SwiftData. It is
// intentionally kept OUT of the fast `swift test` loop: the pure TravelTribeCore package
// tests without a simulator, and this layer is validated by running the SAME
// RepositoryContractTests against its SwiftData implementation.
let commonSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "TravelTribePersistence",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "TravelTribePersistence", targets: ["TTPersistenceSwiftData"]),
    ],
    dependencies: [
        .package(path: "../TravelTribeCore"),
        // The umbrella `Supabase` product (not the individual Auth/PostgREST/Storage
        // products) so `SupabaseClient` auto-syncs the current auth session's access
        // token into every database/storage request — hand-rolling that header
        // synchronization between separate clients is a real correctness risk this
        // avoids. It transitively links Realtime even though nothing here calls it (the
        // sync design is pull-on-load + push-on-write, no live websocket layer) — that's
        // a safe, unused-but-compiled tradeoff, not a behavior risk.
        .package(url: "https://github.com/supabase/supabase-swift", from: "2.0.0"),
    ],
    targets: [
        .target(
            name: "TTPersistenceSwiftData",
            dependencies: [
                .product(name: "TravelTribeCore", package: "TravelTribeCore"),
                .product(name: "Supabase", package: "supabase-swift"),
            ],
            swiftSettings: commonSwiftSettings
        ),
        .testTarget(
            name: "TTPersistenceSwiftDataTests",
            dependencies: [
                "TTPersistenceSwiftData",
                .product(name: "TravelTribeCore", package: "TravelTribeCore"),
            ],
            swiftSettings: commonSwiftSettings
        ),
    ]
)
