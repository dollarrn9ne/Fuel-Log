// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "FuelLogShared",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macCatalyst(.v17),
        .watchOS(.v10)
    ],
    products: [
        .library(
            name: "FuelLogShared",
            targets: ["FuelLogShared"]
        )
    ],
    targets: [
        .target(
            name: "FuelLogShared",
            resources: [.process("Localizable.xcstrings")]
        )
    ]
)
