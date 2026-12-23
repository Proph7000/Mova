// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mova",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "Mova",
            path: "Sources/Mova",
            swiftSettings: [
                // The CGEventTap C callback bridging is easier under the v5
                // language mode; strict concurrency will be tightened later.
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("Combine"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
