import Foundation
import GuBoxKit

/// Speaks MCP with one agent: a JSON-RPC message per line, in and out.
public actor AgentServer {
    private static let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    /// An hour, for a user who is away from the Mac.
    static let longestQuestion = 60 * 60

    private let abilities: AgentAbilities
    private let version: String
    private let project: String?
    private let send: @Sendable (Data) -> Void
    /// Tells this session apart from others that keep the Mac awake.
    private let owner = UUID().uuidString
    private var agent = "Agent"
    private var keepsAwake = false
    private var listed: [String]?
    private var running: [JSON.ID: Task<Void, Never>] = [:]

    /// `project`: the folder the agent works in.
    public init(abilities: AgentAbilities, version: String, folder: String, send: @escaping @Sendable (Data) -> Void) {
        self.abilities = abilities
        self.version = version
        self.send = send
        let isPlain = ["/", NSHomeDirectory()].contains(folder)
        project = isPlain ? nil : (folder as NSString).lastPathComponent
    }

    // MARK: - Messages

    public func receive(_ line: Data) {
        guard let message = try? JSONDecoder().decode(JSON.self, from: line) else {
            return reply(to: .null, error: -32700, "Not JSON")
        }
        guard let method = message["method"]?.string else {
            // Answers are not expected, as nothing is asked of the agent.
            if message["result"] == nil, message["error"] == nil { reply(to: message["id"] ?? .null, error: -32600, "Not a request") }
            return
        }
        let parameters = message["params"] ?? [:]
        guard let id = message["id"] else {
            if method == "notifications/cancelled", let id = parameters["requestId"].flatMap(JSON.ID.init) {
                running.removeValue(forKey: id)?.cancel()
            }
            return
        }
        switch method {
        case "initialize": initialize(id, parameters)
        case "ping": reply(to: id, [:])
        case "tools/list":
            let calls = offered
            listed = calls.map(\.rawValue)
            reply(to: id, ["tools": .array(calls.map(\.description))])
        case "tools/call": start(id, parameters)
        default: reply(to: id, error: -32601, "No method \(method)")
        }
    }

    /// The user changed a switch, or added or removed the Notch.
    public func toolsMayHaveChanged() {
        guard let listed, listed != offered.map(\.rawValue) else { return }
        self.listed = nil
        write(["jsonrpc": "2.0", "method": "notifications/tools/list_changed"])
    }

    /// The agent is gone.
    public func end() async {
        for task in running.values { task.cancel() }
        running = [:]
        if keepsAwake { _ = await abilities.ask(.awake(minutes: nil, owner: owner), 2) }
    }

    private var offered: [AgentCall] {
        let tools = abilities.offered()
        return AgentCall.allCases.filter { tools.contains($0.tool) }
    }

    private func initialize(_ id: JSON, _ parameters: JSON) {
        let client = parameters["clientInfo"]
        let name = client?["title"]?.string ?? client?["name"]?.string ?? agent
        agent = Self.title(name)
        let asked = parameters["protocolVersion"]?.string
        reply(to: id, [
            "protocolVersion": .string(asked.flatMap { Self.versions.contains($0) ? $0 : nil } ?? Self.versions[0]),
            "capabilities": ["tools": ["listChanged": true]],
            "serverInfo": ["name": "gubox", "title": "guBOX", "version": .string(version)],
            "instructions": """
                guBOX is an app on the user's Mac. These tools show things in its notch panel and read the Mac's figures. \
                The user picks which tools there are on guBOX's MCP page; with none listed, MCP is off there.
                """
        ])
    }

    private func reply(to id: JSON, _ result: JSON) { write(["jsonrpc": "2.0", "id": id, "result": result]) }

    private func reply(to id: JSON, error code: Int, _ text: String) {
        write(["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(text)]])
    }

    private func write(_ message: JSON) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        guard var data = try? encoder.encode(message) else { return }
        data.append(10)
        send(data)
    }

    // MARK: - Calls

    private func start(_ id: JSON, _ parameters: JSON) {
        guard let key = JSON.ID(id), let name = parameters["name"]?.string, let call = AgentCall(rawValue: name) else {
            return reply(to: id, error: -32602, "No such tool")
        }
        let token = parameters["_meta"]?["progressToken"]
        running[key] = Task {
            // Agents that stop waiting after a minute wait longer when they hear something.
            let progress = token.map { token in
                Task {
                    var count = 0
                    while (try? await Task.sleep(for: .seconds(20))) != nil {
                        count += 1
                        write(["jsonrpc": "2.0", "method": "notifications/progress", "params": ["progressToken": token, "progress": .int(count)]])
                    }
                }
            }
            let result: AgentReply
            do {
                result = try await run(call, parameters["arguments"] ?? [:])
            } catch {
                result = .failed((error as? CallError)?.text ?? "Stopped.")
            }
            progress?.cancel()
            // A cancelled call gets no answer.
            guard running.removeValue(forKey: key) != nil else { return }
            reply(to: id, ["content": [["type": "text", "text": .string(result.text)]], "isError": .bool(!result.isDone)])
        }
    }

    private func run(_ call: AgentCall, _ arguments: JSON) async throws -> AgentReply {
        guard abilities.offered().contains(call.tool) else {
            return .failed("Not available: the user switched this off on guBOX's MCP page, or removed the Notch.")
        }
        switch call {
        case .showAlert:
            let title = try text("title", in: arguments, limit: AgentCall.maxTitle)
            return await askNotch(.alert(title: title, level: arguments["level"]?.string ?? "", source: source))
        case .askQuestion:
            let question = try text("question", in: arguments, limit: AgentCall.maxQuestion)
            let choices = (arguments["choices"]?.array ?? []).compactMap { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard (1...AgentCall.maxChoices).contains(choices.count), Set(choices).count == choices.count,
                  choices.allSatisfy({ (1...AgentCall.maxChoice).contains($0.count) }) else {
                throw CallError(text: "choices must be 1 to \(AgentCall.maxChoices) different texts of up to \(AgentCall.maxChoice) characters.")
            }
            return await askNotch(.question(title: question, choices: choices, source: source), seconds: Self.longestQuestion,
                                  otherwise: "No answer: the question went away without one.")
        case .addToShelf:
            let paths = (arguments["paths"]?.array ?? []).compactMap(\.string).map { ($0 as NSString).expandingTildeInPath }
            guard (1...AgentCall.maxFiles).contains(paths.count), paths.allSatisfy({ $0.hasPrefix("/") }) else {
                throw CallError(text: "paths must be 1 to \(AgentCall.maxFiles) absolute paths.")
            }
            if let missing = paths.first(where: { !FileManager.default.fileExists(atPath: $0) }) {
                throw CallError(text: "There is no file at \(missing).")
            }
            return await askNotch(.shelf(paths: paths))
        case .keepAwake:
            guard let minutes = arguments["minutes"]?.int, (0...AgentCall.maxMinutes).contains(minutes) else {
                throw CallError(text: "minutes must be a whole number from 0 to \(AgentCall.maxMinutes).")
            }
            let reply = await askNotch(.awake(minutes: minutes == 0 ? nil : minutes, owner: owner))
            if reply.isDone { keepsAwake = minutes > 0 }
            return reply
        case .figures:
            return .done(await abilities.figures())
        case .diskUsage:
            return .done(try await abilities.diskUsage(arguments["folder"]?.string))
        case .cleanable:
            return .done(await abilities.cleanable())
        case .connections:
            return await abilities.ask(.connections(app: arguments["app"]?.string), 10)
                ?? .failed("Nothing is recorded now. The user can start recording on guBOX's Network page.")
        }
    }

    /// The agents guBOX adds itself to, by the names they go by here.
    private static func title(_ name: String) -> String {
        if name == "claude-code" { return "Claude Code" }
        if name.hasPrefix("codex") { return "Codex" }
        return name.lowercased().hasPrefix("antigravity") ? "Antigravity" : name
    }

    private var source: String { [agent, project].compactMap { $0 }.joined(separator: ", ") }

    private func askNotch(_ request: AgentRequest, seconds: Int = 10,
                          otherwise text: String = "guBOX's Notch isn't running, so this did nothing.") async -> AgentReply {
        await abilities.ask(request, seconds) ?? .failed(text)
    }

    private func text(_ key: String, in arguments: JSON, limit: Int) throws -> String {
        let text = arguments[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Not shortened here, as the end can change what it says.
        guard (1...limit).contains(text.count) else { throw CallError(text: "\(key) must have 1 to \(limit) characters.") }
        return text
    }
}

extension JSON {
    /// What tells requests apart: a number or a text.
    enum ID: Hashable {
        case int(Int), string(String)

        init?(_ json: JSON) {
            switch json {
            case .int(let int): self = .int(int)
            case .string(let string): self = .string(string)
            default: return nil
            }
        }
    }
}
