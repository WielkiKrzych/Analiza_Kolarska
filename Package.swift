// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AK",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AK", targets: ["AK"])
    ],
    targets: [
        .executableTarget(
            name: "AK",
            path: "Sources/AK",
            swiftSettings: [.unsafeFlags(["-Xcc", "-DACCELERATE_NEW_LAPACK"])],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedLibrary("ak_core"),
                .unsafeFlags(["-L", "rust/target/release"])
            ]
        ),
        .testTarget(
            name: "AKTests",
            dependencies: ["AK"],
            path: "Tests/AKTests",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedLibrary("ak_core"),
                .unsafeFlags(["-L", "rust/target/release"])
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)
