// swift-tools-version: 6.2
import PackageDescription

/// The Windows tests, built on Linux and run under Wine (README.md): CI's tool, no part of swift_sql.
let package = Package(
    name: "windows_tests",
    targets: [.executableTarget(name: "windows_tests")],
    swiftLanguageModes: [.v6]
)
