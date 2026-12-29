import Foundation

/// guBOX in Claude Code's list of MCP servers. Claude Code itself makes the change.
public enum AgentRegistration {
    public static let name = "gubox"

    public enum State: Equatable, Sendable {
        case connected, notConnected
        /// Claude Code starts another copy of guBOX.
        case otherCopy
        case noClaude
    }

    /// The MCP server inside this guBOX.
    public static var server: URL { GuBoxProcess.dashboardPlace.appendingPathComponent("Contents/MacOS/GuBoxMCP") }

    /// What other agents need, in the form most of them read.
    public static var setup: String {
        let servers = ["mcpServers": [name: ["command": server.path]]]
        let data = try? JSONSerialization.data(withJSONObject: servers, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    public static func state() async -> State {
        await Task.detached(priority: .userInitiated) {
            guard let command = registered(in: settings) else {
                return claude() == nil ? .noClaude : .notConnected
            }
            return command == server.path ? .connected : .otherCopy
        }.value
    }

    private static var settings: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json") }

    /// The program Claude Code starts for guBOX. Nothing else in the file is looked at.
    static func registered(in file: URL) -> String? {
        guard let data = try? Data(contentsOf: file),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let own = (all["mcpServers"] as? [String: Any])?[name] as? [String: Any] else { return nil }
        return own["command"] as? String
    }

    /// Takes this copy out, or one that is gone. Another copy that is still there stays.
    public static func disconnectOwn() async {
        guard let command = registered(in: settings), command == server.path || !FileManager.default.fileExists(atPath: command) else { return }
        await disconnect()
    }

    /// Adds this copy, in place of another one. False when Claude Code refused.
    public static func connect() async -> Bool {
        await disconnect()
        return await run(["mcp", "add", "--scope", "user", name, "--", server.path])
    }

    @discardableResult
    private static func disconnect() async -> Bool {
        await run(["mcp", "remove", "--scope", "user", name])
    }

    private static func run(_ arguments: [String]) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            guard let claude = claude() else { return false }
            let process = Process()
            process.executableURL = claude
            process.arguments = arguments
            process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            // Claude Code from npm starts node, which is often next to it.
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = ([claude.deletingLastPathComponent().path] + folders + ["/usr/bin", "/bin"]).joined(separator: ":")
            process.environment = environment
            for output in [\Process.standardOutput, \.standardError] { process[keyPath: output] = FileHandle.nullDevice }
            process.standardInput = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return false }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }.value
    }

    private static var folders: [String] {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.volta/bin"]
    }

    private static func claude() -> URL? {
        folders.map { URL(fileURLWithPath: $0 + "/claude") }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
