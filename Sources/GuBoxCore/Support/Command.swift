import Foundation

/// Runs one of macOS's own command line tools and returns what it prints.
enum Command {
    static func output(_ path: String, _ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = ["LC_ALL": "C"]
        process.qualityOfService = .utility
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }

    static func text(_ path: String, _ arguments: [String]) -> String {
        output(path, arguments).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
