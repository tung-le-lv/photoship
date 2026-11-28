// swift-tools-version:6.0
import Foundation
import PackageDescription

// Workaround for Command Line Tools-only setups (no Xcode): the swiftbuild backend's explicit-module
// scan intermittently omits the swift-testing macro plugin. Point the compiler at it directly.
let cltTestingPlugins = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testSwiftSettings: [SwiftSetting] =
    FileManager.default.fileExists(atPath: cltTestingPlugins) && !FileManager.default.fileExists(atPath: "/Applications/Xcode.app")
    ? [.unsafeFlags(["-plugin-path", cltTestingPlugins])]
    : []

let package = Package(
    name: "Photoship",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Photoship", targets: ["Photoship"]),
        .executable(name: "photoship-bench", targets: ["photoship-bench"]),
        .library(name: "PhotoshipCore", targets: ["PhotoshipCore"]),
    ],
    targets: [
        .target(
            name: "PhotoshipCore",
            resources: [.copy("Resources/styles")]
        ),
        .executableTarget(
            name: "Photoship",
            dependencies: ["PhotoshipCore"]
        ),
        .executableTarget(
            name: "photoship-bench",
            dependencies: ["PhotoshipCore"]
        ),
        .testTarget(
            name: "PhotoshipCoreTests",
            dependencies: ["PhotoshipCore"],
            resources: [.copy("Fixtures")],
            swiftSettings: testSwiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
