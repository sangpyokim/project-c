// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AnkiKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AnkiKit", targets: ["AnkiKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/open-spaced-repetition/swift-fsrs", from: "6.0.0"),
        .package(url: "https://github.com/weichsel/ZIPFoundation", .upToNextMinor(from: "0.9.0")),
        .package(url: "https://github.com/facebook/zstd", from: "1.6.0"),
    ],
    targets: [
        .target(
            name: "AnkiKit",
            dependencies: [
                .product(name: "FSRS", package: "swift-fsrs"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                .product(name: "libzstd", package: "zstd"),
            ]
        ),
        .testTarget(
            name: "AnkiKitTests",
            dependencies: [
                "AnkiKit",
                .product(name: "FSRS", package: "swift-fsrs"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
    ]
)
