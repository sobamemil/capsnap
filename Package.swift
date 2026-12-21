// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CapSnap",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .executable(name: "CapSnap", targets: ["CapSnap"]),
    ],
    targets: [
        // Minimal C bridge that declares and links the IOKit HID symbols
        // CapSnap needs, independent of Xcode SDK header drift.
        .target(
            name: "CHIDSystem",
            path: "Sources/CHIDSystem",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        .target(
            name: "Core",
            path: "Sources/Core"
        ),
        .executableTarget(
            name: "CapSnap",
            dependencies: ["Core", "CHIDSystem"],
            path: "Sources/App"
        ),
        .testTarget(
            name: "CoreTests",
            dependencies: ["Core"],
            path: "Tests/CoreTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
