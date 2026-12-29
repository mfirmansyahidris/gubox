import AppKit

/// An agent that guBOX can add itself to, as an MCP server for all its projects.
public enum AgentApp: String, CaseIterable, Identifiable, Sendable {
    case claude, codex, antigravity

    public enum State: Equatable, Sendable {
        case added, notAdded
        /// The agent starts another copy of guBOX.
        case otherCopy
    }

    public var id: String { rawValue }

    /// Nil when the agent is not on this Mac.
    public func state() async -> State? {
        await Task.detached(priority: .userInitiated) {
            guard isHere else { return nil }
            guard let command = registered(in: settings) else { return .notAdded }
            return command == AgentRegistration.server.path ? .added : .otherCopy
        }.value
    }

    /// Adds this copy, in place of another one. False when it did not work.
    public func add() async -> Bool {
        await Task.detached(priority: .userInitiated) {
            let server = AgentRegistration.server.path, name = AgentRegistration.name
            switch self {
            case .claude:
                _ = run(["mcp", "remove", "--scope", "user", name])
                return run(["mcp", "add", "--scope", "user", name, "--", server])
            case .codex:
                return run(["mcp", "add", name, "--", server])
            case .antigravity:
                return Self.write(server, to: settings)
            }
        }.value
    }

    public func remove() async -> Bool {
        await Task.detached(priority: .userInitiated) {
            switch self {
            case .claude: run(["mcp", "remove", "--scope", "user", AgentRegistration.name])
            case .codex: run(["mcp", "remove", AgentRegistration.name])
            case .antigravity: Self.write(nil, to: settings)
            }
        }.value
    }

    private var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// Where the agent keeps its MCP servers.
    private var settings: URL {
        switch self {
        case .claude: home.appendingPathComponent(".claude.json")
        case .codex: home.appendingPathComponent(".codex/config.toml")
        case .antigravity: home.appendingPathComponent(".gemini/config/mcp_config.json")
        }
    }

    private var isHere: Bool {
        switch self {
        case .claude, .codex: program != nil
        case .antigravity: app("com.google.antigravity") != nil || Self.find("agy") != nil
        }
    }

    // MARK: Reading

    /// The program the agent starts for guBOX. Nothing else in the file is used.
    func registered(in file: URL) -> String? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        if self == .codex { return Self.command(inTOML: String(decoding: data, as: UTF8.self)) }
        let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return ((all?["mcpServers"] as? [String: Any])?[AgentRegistration.name] as? [String: Any])?["command"] as? String
    }

    /// `command` in the table `[mcp_servers.gubox]`, the way Codex writes it.
    static func command(inTOML text: String) -> String? {
        let name = AgentRegistration.name
        var isOurs = false
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") {
                isOurs = line.hasPrefix("[mcp_servers.\(name)]") || line.hasPrefix("[mcp_servers.\"\(name)\"]")
            } else if isOurs, let equals = line.firstIndex(of: "="), line[..<equals].trimmingCharacters(in: .whitespaces) == "command" {
                let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                if value.hasPrefix("'") { return value.dropFirst().split(separator: "'", omittingEmptySubsequences: false).first.map(String.init) }
                // A basic string of TOML reads like one of JSON.
                return try? JSONDecoder().decode(String.self, from: Data(value.utf8))
            }
        }
        return nil
    }

    // MARK: Changing

    /// Puts guBOX in the list, or takes it out with nil. Antigravity has no command for it. A
    /// file that can't be read as JSON is left as it is.
    static func write(_ server: String?, to link: URL) -> Bool {
        let file = link.resolvingSymlinksInPath(), files = FileManager.default
        var all: [String: Any] = [:]
        if files.fileExists(atPath: file.path) {
            guard let data = try? Data(contentsOf: file) else { return false }
            if !data.allSatisfy({ [9, 10, 13, 32].contains($0) }) {
                guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
                all = object
            }
        } else if server == nil {
            return true
        }
        guard all["mcpServers"] == nil || all["mcpServers"] is [String: Any] else { return false }
        var servers = all["mcpServers"] as? [String: Any] ?? [:]
        servers[AgentRegistration.name] = server.map { ["command": $0] }
        all["mcpServers"] = servers

        // The other servers in it may hold keys, so the new file is never open to others.
        let mode = (try? files.attributesOfItem(atPath: file.path))?[.posixPermissions] ?? 0o600
        let new = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).\(UUID().uuidString)")
        try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              files.createFile(atPath: new.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
        try? files.setAttributes([.posixPermissions: mode], ofItemAtPath: new.path)
        guard rename(new.path, file.path) == 0 else {
            try? files.removeItem(at: new)
            return false
        }
        return true
    }

    private func run(_ arguments: [String]) -> Bool {
        guard let program else { return false }
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        process.currentDirectoryURL = home
        // An agent from npm starts node, which is often next to it.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = ([program.deletingLastPathComponent().path] + Self.folders + ["/usr/bin", "/bin"]).joined(separator: ":")
        process.environment = environment
        for output in [\Process.standardOutput, \.standardError] { process[keyPath: output] = FileHandle.nullDevice }
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    // MARK: Finding

    private var program: URL? {
        switch self {
        case .claude: return Self.find("claude")
        case .codex:
            // Also part of the ChatGPT app, with the same settings.
            let inside = app("com.openai.codex").map { app in
                ["codex-cli/bin/codex", "codex"].map { app.appendingPathComponent("Contents/Resources/\($0)") }
            }
            return inside?.first { FileManager.default.isExecutableFile(atPath: $0.path) } ?? Self.find("codex")
        case .antigravity: return nil
        }
    }

    private func app(_ bundleID: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    private static var folders: [String] {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.volta/bin"]
    }

    private static func find(_ name: String) -> URL? {
        folders.map { URL(fileURLWithPath: "\($0)/\(name)") }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

public enum AgentRegistration {
    public static let name = "gubox"

    /// The MCP server inside this guBOX.
    public static var server: URL { GuBoxProcess.dashboardPlace.appendingPathComponent("Contents/MacOS/GuBoxMCP") }

    /// What other agents need, in the form most of them read.
    public static var setup: String {
        let servers = ["mcpServers": [name: ["command": server.path]]]
        let data = try? JSONSerialization.data(withJSONObject: servers, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Takes this copy out of every agent, or one that is gone. Another copy that is still
    /// there stays.
    public static func removeOwn() async {
        for app in AgentApp.allCases { await app.removeOwn() }
    }
}

extension AgentApp {
    fileprivate func removeOwn() async {
        guard let command = registered(in: settings),
              command == AgentRegistration.server.path || !FileManager.default.fileExists(atPath: command) else { return }
        _ = await remove()
    }
}
