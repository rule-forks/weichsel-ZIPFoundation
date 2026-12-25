// swift-tools-version: 6.4

import PackageDescription

// The privacy manifest is for Apple's platforms only, and SwiftPM has no platform condition for a resource.
#if canImport(Darwin)
    let resources: [Resource] = [.copy("Resources/PrivacyInfo.xcprivacy")]
#else
    let resources: [Resource] = []
#endif

let package = Package(
    name: "weichsel-zipfoundation",
    platforms: [
        .macOS(.v27),
        .iOS(.v27),
        .tvOS(.v27),
        .watchOS(.v27),
        .visionOS(.v27),
    ],
    products: [
        .library(name: "ZIPFoundation", targets: ["ZIPFoundation"])
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/byte", branch: "main"),
        .package(url: "https://github.com/rule-codes/crc", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-1951", branch: "main"),
        .package(url: "https://github.com/rule-codes/iso-21320-1", branch: "main"),
    ],
    targets: [
        .target(
            name: "ZIPFoundation",
            dependencies: [
                .product(name: "Byte", package: "byte"),
                .product(name: "CRC", package: "crc"),
                .product(name: "IETF RFC 1951", package: "ietf-rfc-1951"),
                .product(name: "ISO 21320-1", package: "iso-21320-1"),
            ],
            resources: resources
        ),
        .testTarget(
            name: "ZIPFoundationTests",
            dependencies: [
                .target(name: "ZIPFoundation")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "ZIPFoundation Fork Tests",
            dependencies: [
                .target(name: "ZIPFoundation")
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

for target in package.targets where ![.system, .binary, .plugin, .macro, .test].contains(target.type) {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .strictMemorySafety(),
            .enableUpcomingFeature("ExistentialAny"),
            .enableUpcomingFeature("InternalImportsByDefault"),
            .enableUpcomingFeature("MemberImportVisibility"),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableExperimentalFeature("Lifetimes"),
            .treatAllWarnings(as: .error),
        ]
}
