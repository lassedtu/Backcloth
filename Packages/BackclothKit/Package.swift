// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BackclothKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .library(name: "Imaging", targets: ["Imaging"]),
        .library(name: "Providers", targets: ["Providers"]),
        .library(name: "Scheduling", targets: ["Scheduling"]),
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
        .target(name: "Providers"),
        .target(name: "Scheduling", dependencies: ["Core"]),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
        .testTarget(name: "ImagingTests", dependencies: ["Imaging"]),
        .testTarget(name: "SchedulingTests", dependencies: ["Scheduling", "Core"]),
        .testTarget(name: "ProvidersTests", dependencies: ["Providers"], resources: [.copy("Fixtures")]),
    ]
)
