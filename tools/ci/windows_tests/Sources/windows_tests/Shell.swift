import Foundation

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Runs a program, its output into `log` (both streams) or this tool's own. Its status; 124 when it was stopped at
/// `timeout`, as timeout(1) says it, and 128 and the signal's number when a signal ended it.
func run(_ program: String, _ arguments: [String], environment: [String: String] = [:], directory: URL? = nil,
         log: URL? = nil, timeout: Int? = nil) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = (timeout.map { ["timeout", "--kill-after=10", "\($0)"] } ?? []) + [program] + arguments
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    process.currentDirectoryURL = directory
    process.standardInput = FileHandle.nullDevice
    if let log {
        if !FileManager.default.fileExists(atPath: log.path) { try Data().write(to: log) }
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        process.standardOutput = handle
        process.standardError = handle
    }
    try process.run()
    process.waitUntilExit()
    return process.terminationReason == .uncaughtSignal ? 128 + process.terminationStatus : process.terminationStatus
}

/// Runs a program that has to succeed.
func check(_ program: String, _ arguments: [String], environment: [String: String] = [:], directory: URL? = nil) throws {
    let status = try run(program, arguments, environment: environment, directory: directory)
    if status != 0 { throw Failure("\(program) \(arguments.joined(separator: " ")): status \(status)") }
}

/// A program's standard output, trimmed.
func output(_ program: String, _ arguments: [String]) throws -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [program] + arguments
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    if process.terminationStatus != 0 { throw Failure("\(program) \(arguments.joined(separator: " ")): status \(process.terminationStatus)") }
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}
