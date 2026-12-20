// swift-tools-version:5.9
// Linux verification package for the JailbreakChecker project.
//
// The Xcode app compiles Core/ and Tests/ into the app target (module
// JailbreakChecker); this package compiles the exact same sources as
// CredenceCore so the detection logic and scoring can be type-checked
// and unit-tested off-platform. Test files switch the import via
// `#if canImport(CredenceCore)`.
//
//   ./sync-and-test.sh

import PackageDescription

let package = Package(
    name: "CredenceCoreVerify",
    targets: [
        .target(
            name: "CredenceCore",
            path: "Sources/CredenceCore"
        ),
        .testTarget(
            name: "CredenceCoreTests",
            dependencies: ["CredenceCore"],
            path: "Tests/CredenceCoreTests"
        ),
    ]
)
