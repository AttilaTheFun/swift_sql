import Foundation

/// swift_sql's tests for Windows, on Arm and x86-64: built here on Linux and run under Wine. README.md has the whole.
///
///   swift run --package-path tools/ci/windows_tests windows_tests <package> <out>
@main struct WindowsTests {
    static func main() {
        let arguments = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0).standardizedFileURL }
        guard arguments.count == 2 else { return end("usage: windows_tests <package> <out>", 2) }
        do {
            let failed = try WindowsTests(package: arguments[0], out: arguments[1]).run()
            if !failed.isEmpty { end("failed: \(failed.joined(separator: ", "))", 1) }
        } catch { end("\(error)", 1) }
    }

    private static func end(_ message: String, _ status: Int32) {
        FileHandle.standardError.write(Data("windows_tests: \(message)\n".utf8))
        exit(status)
    }

    let package: URL
    let out: URL
    private let files = FileManager.default

    init(package: URL, out: URL) { (self.package, self.out) = (package, out) }

    /// The parts that failed. Each part's log and status is left in `out`, whether it passed or not.
    func run() throws -> [String] {
        let work = files.temporaryDirectory.appendingPathComponent("windows_tests-\(ProcessInfo.processInfo.processIdentifier)")
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        try files.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }
        for archive in Archive.allCases { try archive.fetch(into: work) }
        let sdk = WindowsSDK(root: work)
        try sdk.make()
        return try Processor.allCases.compactMap { processor in
            let log = out.appendingPathComponent("\(processor.part).log")
            try? files.removeItem(at: log)
            let status = try test(processor, sdk: sdk, work: work, log: log)
            try Data("\(status)\n".utf8).write(to: out.appendingPathComponent("\(processor.part).status"))
            print("::group::\(processor.triple): status \(status)")
            print(try String(decoding: Data(contentsOf: log), as: UTF8.self))
            print("::endgroup::")
            return status == 0 ? nil : processor.triple
        }
    }

    private func test(_ processor: Processor, sdk: WindowsSDK, work: URL, log: URL) throws -> Int32 {
        // SwiftPM's older build system: the default one finds no platform for 'windows' in a Swift SDK (6.4.2).
        let scratch = work.appendingPathComponent("build-\(processor.part)")
        let built = try windows_tests.run("swift", ["build", "--build-system", "native", "--build-tests", "--package-path", package.path,
                                                    "--scratch-path", scratch.path, "--swift-sdks-path", sdk.bundles.path,
                                                    "--swift-sdk", processor.triple], log: log)
        guard built == 0 else { return built }

        // The program beside its DLLs: Swift's runtime, XCTest and Swift Testing.
        let program = scratch.appendingPathComponent("\(processor.triple)/debug/swift_sqlPackageTests.xctest")
        try checkMachine(of: program, is: processor)
        let folder = work.appendingPathComponent("run-\(processor.part)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try files.copyItem(at: program, to: folder.appendingPathComponent("swift_sqlPackageTests.exe"))
        for source in [work.appendingPathComponent(processor.runtime),
                       try sdk.testLibrary("XCTest").appendingPathComponent("usr/\(processor.testLibraries)"),
                       try sdk.testLibrary("Testing").appendingPathComponent("usr/\(processor.testLibraries)")] {
            for library in try files.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) where library.pathExtension == "dll" {
                try files.copyItem(at: library, to: folder.appendingPathComponent(library.lastPathComponent))
            }
        }

        // A Windows of the run's own. No .NET and no HTML: nothing here uses them.
        let wine = processor == .arm ? "wine" : work.appendingPathComponent("wine-x64/opt/wine-staging/bin/wine").path
        // (Through env, so that no program of Arm's is asked to load it.)
        let preload = processor == .arm ? [] : ["LD_PRELOAD=\(try xstate(in: work).path)"]
        let environment = ["WINEPREFIX": work.appendingPathComponent("wine-\(processor.part)").path, "WINEDEBUG": "-all",
                           "WINEDLLOVERRIDES": "mscoree=;mshtml="]
        defer { _ = try? windows_tests.run(wine + "server", ["-k"], environment: environment) }
        let started = try windows_tests.run("env", preload + [wine, "wineboot", "--init"], environment: environment, log: log, timeout: 180)
        guard started == 0 else { return started }
        return try windows_tests.run("env", preload + [wine, "swift_sqlPackageTests.exe"], environment: environment, directory: folder, log: log, timeout: 300)
    }

    /// The program is the processor's: a build system that ignores the triple says nothing.
    private func checkMachine(of program: URL, is processor: Processor) throws {
        let bytes = try Data(contentsOf: program)
        let header = (0..<4).reduce(0) { $0 | Int(bytes[60 + $1]) << (8 * $1) }
        let machine = UInt16(bytes[header + 4]) | UInt16(bytes[header + 5]) << 8
        guard machine == processor.machine else {
            throw Failure("the tests were built for \(String(machine, radix: 16)), not \(String(processor.machine, radix: 16))")
        }
    }

    /// xstate.c, built for the x86-64 Linux that Wine is a program of.
    private func xstate(in work: URL) throws -> URL {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../xstate.c").standardizedFileURL
        let library = work.appendingPathComponent("xstate.so")
        try check("clang", ["--target=x86_64-linux-gnu", "-O2", "-Wall", "-Werror", "-shared", "-fPIC", "-ffreestanding", "-nostdlib",
                            "-fuse-ld=lld", "-o", library.path, source.path, "/lib/x86_64-linux-gnu/libc.so.6"])
        return library
    }
}
