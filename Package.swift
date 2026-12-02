// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "BusTracker51B",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "BusTracker51B", targets: ["BusTrackerApp"]),
        .library(name: "BusTrackerCore", targets: ["BusTrackerCore"])
    ],
    targets: [
        .target(
            name: "BusTrackerCore",
            path: "Sources/BusTrackerCore"
        ),
        .executableTarget(
            name: "BusTrackerApp",
            dependencies: ["BusTrackerCore"],
            path: "Sources/BusTrackerApp"
        ),
        .testTarget(
            name: "BusTrackerCoreTests",
            dependencies: ["BusTrackerCore"],
            path: "Tests/BusTrackerCoreTests"
        )
    ]
)
