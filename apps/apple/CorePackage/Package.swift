// swift-tools-version: 6.0
// Local SwiftPM wrapper exposing the Rust core (AppCoreFFI.xcframework) plus the
// UniFFI-generated Swift bindings as a single `AppCore` library.
// Run `just build-apple` before resolving this package.
import PackageDescription

let package = Package(
    name: "CorePackage",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AppCore", targets: ["AppCore"]),
    ],
    targets: [
        .binaryTarget(
            name: "AppCoreFFI",
            path: "../../../generated/apple/AppCoreFFI.xcframework"
        ),
        .target(
            name: "AppCore",
            dependencies: ["AppCoreFFI"],
            // UniFFI-generated code predates Swift 6 strict concurrency checking.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
