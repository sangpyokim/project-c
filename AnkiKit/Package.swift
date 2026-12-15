// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AnkiKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AnkiKit", targets: ["AnkiKit"]),
        .library(name: "ToeicKit", targets: ["ToeicKit"]),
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
        // 토익 문제 풀이 로직 (문제집, 문제 고르기, 오답 복습 일정, 기록 집계). 화면 없는 순수 로직.
        .target(
            name: "ToeicKit",
            dependencies: [
                .product(name: "FSRS", package: "swift-fsrs"),
            ]
        ),
        .testTarget(
            name: "ToeicKitTests",
            dependencies: [
                "ToeicKit",
                .product(name: "FSRS", package: "swift-fsrs"),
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
