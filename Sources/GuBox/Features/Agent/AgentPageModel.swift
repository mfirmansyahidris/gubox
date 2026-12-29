import GuBoxKit
import Observation

/// The switches of the MCP page, and whether Claude Code knows this guBOX.
@MainActor
@Observable
final class AgentPageModel {
    private(set) var isOn = AgentAccess.isOn()
    private(set) var tools = Set(AgentTool.allCases.filter { $0.isOn() })
    /// Nil until it is known.
    private(set) var registration: AgentRegistration.State?
    private(set) var isWorking = false
    /// Claude Code would not add guBOX.
    private(set) var hasFailed = false

    func refresh() async {
        guard !isWorking else { return }
        registration = await AgentRegistration.state()
    }

    /// With the switch, guBOX goes into Claude Code's list, or out of it.
    func setOn(_ isOn: Bool) {
        self.isOn = isOn
        AgentAccess.set(isOn)
        GuBoxMessage.agentChanged.post()
        Task { isOn ? await connect() : await disconnect() }
    }

    func set(_ tool: AgentTool, _ isOn: Bool) {
        if isOn { tools.insert(tool) } else { tools.remove(tool) }
        tool.set(isOn)
        GuBoxMessage.agentChanged.post()
    }

    func connect() async {
        guard !isWorking else { return }
        isWorking = true
        hasFailed = false
        registration = await AgentRegistration.state()
        if registration == .notConnected || registration == .otherCopy {
            hasFailed = await !AgentRegistration.connect()
            registration = await AgentRegistration.state()
        }
        isWorking = false
        // Switched off again meanwhile.
        if !isOn { await disconnect() }
    }

    private func disconnect() async {
        guard !isWorking else { return }
        isWorking = true
        hasFailed = false
        await AgentRegistration.disconnectOwn()
        registration = await AgentRegistration.state()
        isWorking = false
        if isOn { await connect() }
    }
}
