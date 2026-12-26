import Foundation

/// A Windows the tests are built for and run as.
enum Processor: CaseIterable {
    case arm, x64

    var triple: String { self == .arm ? "aarch64-unknown-windows-msvc" : "x86_64-unknown-windows-msvc" }
    /// Swift's folder of import libraries, and Microsoft's.
    var swiftName: String { self == .arm ? "aarch64" : "x86_64" }
    var microsoftName: String { self == .arm ? "arm64" : "x64" }
    /// XCTest's and Swift Testing's folder of DLLs.
    var testLibraries: String { self == .arm ? "bin64a" : "bin64" }
    var runtime: String { self == .arm ? "swift-windows-sdk/runtime/aarch64" : "runtime-x86_64" }
    /// The machine field of its programs' headers.
    var machine: UInt16 { self == .arm ? 0xaa64 : 0x8664 }
    /// The proof's part (release.yml): <part>.log and <part>.status.
    var part: String { self == .arm ? "windows" : "windows-x64" }
}
