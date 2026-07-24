// swift-tools-version: 6.1
import PackageDescription

// Shared across every target.
//
// `.macOS(.v15)` on the platforms list is load-bearing: it is what allows
// `swift build` / `swift test` to run this package without a simulator or an
// iOS SDK. Removing it does not break the app build, but it silently destroys
// the fast test loop, so treat it as part of the architecture.
let commonSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "TravelTribeCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "TravelTribeCore",
            targets: [
                "TTFoundation",
                "TTDomain",
                "TTExpenseEngine",
                "TTPermissions",
                "TTItineraryEngine",
                "TTRepositoryInterfaces",
                "TTApplication",
                "TTTestSupport",
            ]
        ),
    ],
    targets: [
        // MARK: - Pure value types, money, and the rounding allocator.
        .target(
            name: "TTFoundation",
            swiftSettings: commonSwiftSettings
        ),
        .testTarget(
            name: "TTFoundationTests",
            dependencies: ["TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),

        // MARK: - Entities. Value types only, with sync metadata and merge rules.
        .target(
            name: "TTDomain",
            dependencies: ["TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),
        .testTarget(
            name: "TTDomainTests",
            dependencies: ["TTDomain", "TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),

        // MARK: - Splits, balances, settlements, reports. Highest correctness stakes.
        .target(
            name: "TTExpenseEngine",
            dependencies: ["TTDomain", "TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),
        .testTarget(
            name: "TTExpenseEngineTests",
            dependencies: ["TTExpenseEngine", "TTDomain", "TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),

        // MARK: - Role/capability rules. One pure function for enforcement and UI alike.
        .target(
            name: "TTPermissions",
            dependencies: ["TTDomain"],
            swiftSettings: commonSwiftSettings
        ),
        .testTarget(
            name: "TTPermissionsTests",
            dependencies: ["TTPermissions", "TTDomain", "TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),

        // MARK: - Day bucketing, conflict detection, reorder, vote tally, promotion.
        .target(
            name: "TTItineraryEngine",
            dependencies: ["TTDomain", "TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),
        .testTarget(
            name: "TTItineraryEngineTests",
            dependencies: ["TTItineraryEngine", "TTDomain", "TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),

        // MARK: - Repository protocols. Interfaces only; zero implementations.
        .target(
            name: "TTRepositoryInterfaces",
            dependencies: ["TTDomain"],
            swiftSettings: commonSwiftSettings
        ),

        // MARK: - In-memory fakes, fixtures, deterministic id/clock helpers.
        .target(
            name: "TTTestSupport",
            dependencies: ["TTRepositoryInterfaces", "TTDomain", "TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),

        // MARK: - Use cases and @Observable @MainActor view models. NO SwiftUI import.
        .target(
            name: "TTApplication",
            dependencies: [
                "TTRepositoryInterfaces", "TTDomain", "TTFoundation",
                "TTExpenseEngine", "TTItineraryEngine", "TTPermissions",
            ],
            swiftSettings: commonSwiftSettings
        ),

        // Generic conformance suite: any repository implementation must pass it. Runs
        // against the in-memory fakes now; the SwiftData impl is dropped in later.
        .testTarget(
            name: "RepositoryContractTests",
            dependencies: ["TTTestSupport", "TTRepositoryInterfaces", "TTDomain", "TTFoundation"],
            swiftSettings: commonSwiftSettings
        ),
        .testTarget(
            name: "TTApplicationTests",
            dependencies: ["TTApplication", "TTTestSupport", "TTDomain", "TTFoundation", "TTExpenseEngine"],
            swiftSettings: commonSwiftSettings
        ),
    ]
)
