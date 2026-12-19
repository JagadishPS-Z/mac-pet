// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ZeRwN",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ZeRwNCore", targets: ["ZeRwNCore"]),
        .executable(name: "ZeRwN", targets: ["ZeRwN"])
    ],
    targets: [
        .target(
            name: "ZeRwNCore",
            path: "Sources/ZeRwNCore"
        ),
        .executableTarget(
            name: "ZeRwN",
            dependencies: ["ZeRwNCore"],
            path: "Sources/ZeRwN",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("EventKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Security"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Network"),
                .linkedFramework("CryptoKit")
            ]
        ),
        .testTarget(
            name: "ZeRwNCoreTests",
            dependencies: ["ZeRwNCore"],
            path: "Tests/ZeRwNCoreTests"
        )
    ]
)
