// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EmbyKit",
    platforms: [
        .tvOS(.v18),
        .iOS(.v18),
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "EmbyKit",
            targets: ["EmbyKit"]
        )
    ],
    targets: [
        .target(
            name: "EmbyKit",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .testTarget(
            name: "EmbyKitTests",
            dependencies: ["EmbyKit"]
        )
    ]
)
