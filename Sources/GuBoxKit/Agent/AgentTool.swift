import Foundation

/// What Claude and other agents may use of guBOX, over MCP. Each has a switch of its own.
public enum AgentTool: String, CaseIterable, Identifiable, Sendable {
    // In the notch.
    case alert, question, shelf, awake
    // Read only.
    case figures, disk, connections

    public var id: String { rawValue }

    /// Shown by the Notch helper, so not there without it.
    public var needsNotch: Bool {
        switch self {
        case .alert, .question, .shelf, .awake: true
        case .figures, .disk, .connections: false
        }
    }

    private var key: String { "mcp.tool.\(rawValue)" }

    /// Connections show the user's habits online, so that one is off until switched on.
    public func isOn(in defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? (self != .connections)
    }

    public func set(_ isOn: Bool, in defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        defaults.set(isOn, forKey: key)
    }

    /// Whether an agent can use it now.
    public func isOffered(in defaults: UserDefaults = GuBoxProcess.sharedDefaults, hasNotch: Bool) -> Bool {
        AgentAccess.isOn(in: defaults) && isOn(in: defaults) && (hasNotch || !needsNotch)
    }
}

/// The switch for all of them. Off until the user adds MCP and switches it on.
public enum AgentAccess {
    private static let key = "mcp.on"

    public static func isOn(in defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> Bool {
        GuBoxPage.agent.isAdded(in: defaults) && defaults.bool(forKey: key)
    }

    public static func set(_ isOn: Bool, in defaults: UserDefaults = GuBoxProcess.sharedDefaults) { defaults.set(isOn, forKey: key) }
}

/// What the MCP server asks another guBOX process for.
public enum AgentRequest: Codable, Equatable, Sendable {
    /// `level`: good, warning or critical. `source`: the agent and its project.
    case alert(title: String, level: String, source: String)
    case question(title: String, choices: [String], source: String)
    case shelf(paths: [String])
    /// `minutes` nil: no longer needed. `owner` tells the sessions apart.
    case awake(minutes: Int?, owner: String)
    case connections(app: String?)

    public var tool: AgentTool {
        switch self {
        case .alert: .alert
        case .question: .question
        case .shelf: .shelf
        case .awake: .awake
        case .connections: .connections
        }
    }
}

public struct AgentReply: Codable, Equatable, Sendable {
    public var isDone: Bool
    /// For the agent to read.
    public var text: String

    public static func done(_ text: String) -> Self { Self(isDone: true, text: text) }
    public static func failed(_ text: String) -> Self { Self(isDone: false, text: text) }
}
