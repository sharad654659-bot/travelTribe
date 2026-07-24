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
    ],
    targets: [
        .target(
            name: "TTPersistenceSwiftData",
            dependencies: [
                .product(name: "TravelTribeCore", package: "TravelTribeCore"),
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
