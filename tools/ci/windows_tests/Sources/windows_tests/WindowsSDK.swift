import Foundation

/// Swift for Windows on Linux: this machine's Swift with Swift's and Microsoft's Windows SDKs, as a Swift SDK that
/// `swift build --swift-sdk <triple>` takes. The layout is Isomer's (its tools/windows/defs.bzl says why each step).
struct WindowsSDK {
    let root: URL
    private let files = FileManager.default

    var bundles: URL { root.appendingPathComponent("swift-sdks") }
    var library: URL { root.appendingPathComponent("swift-windows-sdk/Windows.platform/Developer/Library") }
    private var sdk: URL { root.appendingPathComponent("swift-windows-sdk/Windows.platform/Developer/SDKs/Windows.sdk") }

    func testLibrary(_ name: String) throws -> URL {
        let found = try files.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(name + "-") }
        guard found.count == 1 else { throw Failure("one \(name) expected in the Windows SDK, not \(found.count)") }
        return found[0]
    }

    func make() throws {
        let swift = URL(fileURLWithPath: try output("which", ["swiftc"])).resolvingSymlinksInPath().deletingLastPathComponent()
        let usr = swift.deletingLastPathComponent()
        let version = try String(contentsOf: root.appendingPathComponent("swift-windows-sdk/VERSION"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard try output("swift", ["--version"]).contains("Swift version \(version) ") else {
            throw Failure("the Windows SDK is Swift \(version)'s, and this machine's Swift is another")
        }
        var versions: [String: String] = [:]
        for line in try String(contentsOf: root.appendingPathComponent("winsysroot/VERSIONS"), encoding: .utf8).split(separator: "\n") {
            let pair = line.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { versions[String(pair[0])] = String(pair[1]) }
        }
        guard let msvcVersion = versions["msvc"], let kitVersion = versions["sdk"] else { throw Failure("no versions in winsysroot") }
        let msvc = root.appendingPathComponent("winsysroot/VC/Tools/MSVC/\(msvcVersion)")
        let kits = root.appendingPathComponent("winsysroot/Windows Kits/10")
        let headers = kits.appendingPathComponent("Include/\(kitVersion)")

        // The compiler's resources: Windows' modules with this Swift's own clang headers and shims.
        let resources = root.appendingPathComponent("resources")
        try files.createDirectory(at: resources, withIntermediateDirectories: true)
        for entry in try files.contentsOfDirectory(at: sdk.appendingPathComponent("usr/lib/swift"), includingPropertiesForKeys: nil)
            where !["clang", "shims"].contains(entry.lastPathComponent) {
            try files.createSymbolicLink(at: resources.appendingPathComponent(entry.lastPathComponent), withDestinationURL: entry)
        }
        for name in ["clang", "shims"] {
            try files.createSymbolicLink(at: resources.appendingPathComponent(name), withDestinationURL: usr.appendingPathComponent("lib/swift/\(name)"))
        }

        // Swift's module maps of Microsoft's headers, beside those headers; headers they name that this MSVC lacks, empty.
        let share = sdk.appendingPathComponent("usr/share"), msvcHeaders = msvc.appendingPathComponent("include")
        for (name, place) in [
            ("winsdk_um.modulemap", headers.appendingPathComponent("um/module.modulemap")),
            ("winsdk_shared.modulemap", headers.appendingPathComponent("shared/module.modulemap")),
            ("ucrt.modulemap", headers.appendingPathComponent("ucrt/module.modulemap")),
            ("vcruntime.modulemap", msvcHeaders.appendingPathComponent("module.modulemap")),
            ("vcruntime.apinotes", msvcHeaders.appendingPathComponent("vcruntime.apinotes")),
        ] { try files.moveItem(at: share.appendingPathComponent(name), to: place) }
        for name in ["__msvc_bit_utils.hpp", "__msvc_string_view.hpp"] {
            let header = msvcHeaders.appendingPathComponent(name)
            if !files.fileExists(atPath: header.path) { try Data().write(to: header) }
        }
        // XCTest's import library names it so; the archive has this link for Arm alone.
        let imm32 = kits.appendingPathComponent("Lib/\(kitVersion)/um/x64")
        if !files.fileExists(atPath: imm32.appendingPathComponent("Imm32.lib").path) {
            try files.createSymbolicLink(atPath: imm32.appendingPathComponent("Imm32.lib").path, withDestinationPath: "imm32.lib")
        }

        // The Swift SDK.
        let bundle = bundles.appendingPathComponent("windows.artifactbundle"), variant = bundle.appendingPathComponent("windows")
        try files.createDirectory(at: variant, withIntermediateDirectories: true)
        let xctest = try testLibrary("XCTest").appendingPathComponent("usr/lib/swift/windows")
        var triples: [String: Any] = [:]
        for processor in Processor.allCases {
            let c = ["-D_MT", "-D_DLL", "-Xmicrosoft-visualc-tools-root", msvc.path, "-Xmicrosoft-windows-sdk-root", kits.path,
                     "-Xmicrosoft-windows-sdk-version", kitVersion]
            let tests = xctest.appendingPathComponent(processor.swiftName).path
            let swiftOptions = ["-visualc-tools-root", msvc.path, "-windows-sdk-root", kits.path, "-windows-sdk-version", kitVersion,
                                "-use-ld=lld", "-Xcc", "-Xclang", "-Xcc", "-fbuiltin-headers-in-system-modules",
                                "-Xcc", "-D_MT", "-Xcc", "-D_DLL", "-I", xctest.path, "-L", tests]
            let name = processor.microsoftName
            let libraries = [msvc.appendingPathComponent("lib/\(name)"), kits.appendingPathComponent("Lib/\(kitVersion)/ucrt/\(name)"),
                             kits.appendingPathComponent("Lib/\(kitVersion)/um/\(name)")]
            try write(["schemaVersion": "1.0", "rootPath": swift.path,
                       "swiftCompiler": ["extraCLIOptions": swiftOptions], "cCompiler": ["extraCLIOptions": c],
                       "linker": ["extraCLIOptions": libraries.map { "/LIBPATH:\($0.path)" }]],
                      to: variant.appendingPathComponent("\(name).json"))
            triples[processor.triple] = ["sdkRootPath": sdk.path, "swiftResourcesPath": resources.path,
                                         "swiftStaticResourcesPath": resources.path, "toolsetPaths": ["\(name).json"]]
        }
        try write(["schemaVersion": "4.0", "targetTriples": triples], to: variant.appendingPathComponent("swift-sdk.json"))
        try write(["schemaVersion": "1.0", "artifacts": ["windows": ["type": "swiftSDK", "version": version, "variants": [["path": "windows"]]]]],
                  to: bundle.appendingPathComponent("info.json"))
    }

    private func write(_ object: [String: Any], to file: URL) throws {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: file)
    }
}
