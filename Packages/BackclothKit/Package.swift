// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BackclothKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .library(name: "Imaging", targets: ["Imaging"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "Core",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        .target(name: "Imaging"),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
        .testTarget(name: "ImagingTests", dependencies: ["Imaging"]),
    ]
)
