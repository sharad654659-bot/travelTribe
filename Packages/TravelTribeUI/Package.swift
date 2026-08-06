// swift-tools-version: 6.1
import PackageDescription

// The SwiftUI layer. Requires the iOS SDK, so it is built and verified through the app's
// Xcode project in the simulator, not through the pure `swift test` loop. All business
// logic lives in TravelTribeCore's view models; the views here are a thin presentation
// skin over them.
let commonSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "TravelTribeUI",
    platforms: [
        .iOS(.v18),
    ],
    products: [
        .library(name: "TravelTribeUI", targets: ["TravelTribeUI"]),
        .library(name: "TTDesignSystem", targets: ["TTDesignSystem"]),
    ],
    dependencies: [
        .package(path: "../TravelTribeCore"),
        .package(path: "../TravelTribePersistence"),
        .package(url: "https://github.com/supabase/supabase-swift", from: "2.0.0"),
    ],
    targets: [
        .target(
            name: "TTDesignSystem",
            swiftSettings: commonSwiftSettings
        ),
        .target(
            name: "TravelTribeUI",
            dependencies: [
                "TTDesignSystem",
                .product(name: "TravelTribeCore", package: "TravelTribeCore"),
                .product(name: "TravelTribePersistence", package: "TravelTribePersistence"),
                .product(name: "Supabase", package: "supabase-swift"),
            ],
            swiftSettings: commonSwiftSettings
        ),
    ]
)
