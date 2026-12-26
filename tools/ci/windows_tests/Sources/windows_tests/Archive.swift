import Foundation

/// What the job fetches, by SHA-256, from Nimbus' served files (README.md says how each is made).
enum Archive: String, CaseIterable {
    /// Swift 6.4.2's Windows SDK, XCTest and Swift Testing, and its runtime for Arm: Isomer's.
    case swiftSDK = "f553394e76f1abe04a9b0bbd9bb411fe9b59e626ccbc5c9fa07c6e43e3bdc1a9"
    /// Microsoft's headers and import libraries (Windows SDK, MSVC), never redistributed: Isomer's.
    case microsoft = "c800e77cf79ed0174c8a76c9d321f7949524a847d5b70f3cf02b26da6e3f4382"
    /// Swift 6.4.2's runtime for x86-64.
    case x64Runtime = "6c131ed37632134fc62efe89bbd173ee761b69cf7185e9967d80aef3823f4cfe"
    /// Wine Staging 11.23 for x86-64, WineHQ's package. (The Arm one is CI's image's.)
    case x64Wine = "91ce6c9d4f6b0164e411f7769e3d1413915866755a620f9baf91b41aba8960ca"

    /// Fetched, checked and unpacked into `directory`. WINDOWS_TESTS_FILES, off a CI runner: the folder's address the
    /// files are served under by their SHA-256.
    func fetch(into directory: URL) throws {
        let url = if let base = ProcessInfo.processInfo.environment["WINDOWS_TESTS_FILES"] { "\(base)/\(rawValue)" } else {
            try output("/opt/nimbus/bin/nimbus", ["job", "files-url", rawValue])
        }
        let file = directory.appendingPathComponent("\(self).download")
        try check("curl", ["-fsS", "--netrc", "--retry", "3", "-o", file.path, url])
        let sum = try output("sha256sum", [file.path]).prefix(64)
        guard sum == rawValue else { throw Failure("\(self): SHA-256 \(sum), not \(rawValue)") }
        if self == .x64Wine {
            try check("dpkg-deb", ["-x", file.path, directory.appendingPathComponent("wine-x64").path])
        } else {
            try check("tar", ["-xzf", file.path, "-C", directory.path])
        }
        try FileManager.default.removeItem(at: file)
    }
}
