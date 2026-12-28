// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SmoothMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SmoothCore",
            targets: ["SmoothCore"]
        ),
        .executable(
            name: "Smooth",
            targets: ["SmoothMac"]
        )
    ],
    targets: [
        .target(
            name: "SmoothCore",
            path: "Sources/SmoothCore"
        ),
        .executableTarget(
            name: "SmoothMac",
            dependencies: ["SmoothCore"],
            path: "Sources/SmoothMac",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("IOKit")
            ]
        ),
        .testTarget(
            name: "SmoothCoreTests",
            dependencies: ["SmoothCore"],
            path: "Tests/SmoothCoreTests"
        )
    ]
)
