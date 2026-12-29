import GuBoxKit
import Observation

/// The switches of the MCP page, and which agents know this guBOX.
@MainActor
@Observable
final class AgentPageModel {
    private(set) var isOn = AgentAccess.isOn()
    private(set) var tools = Set(AgentTool.allCases.filter { $0.isOn() })
    /// The agents on this Mac.
    private(set) var agents: [AgentApp: AgentApp.State] = [:]
    /// Being added or removed.
    private(set) var working: Set<AgentApp> = []
    /// The last change of these did not work.
    private(set) var failed: Set<AgentApp> = []

    var addedCount: Int { agents.values.filter { $0 == .added }.count }

    func refresh() async {
        for app in AgentApp.allCases where !working.contains(app) {
            let state = await app.state()
            if !working.contains(app), agents[app] != state { agents[app] = state }
        }
    }

    /// Off takes guBOX out of every agent; on leaves it to the user which to add it to.
    func setOn(_ isOn: Bool) {
        self.isOn = isOn
        AgentAccess.set(isOn)
        GuBoxMessage.agentChanged.post()
        failed = []
        guard !isOn else { return }
        Task {
            await AgentRegistration.removeOwn()
            await refresh()
        }
    }

    func set(_ tool: AgentTool, _ isOn: Bool) {
        if isOn { tools.insert(tool) } else { tools.remove(tool) }
        tool.set(isOn)
        GuBoxMessage.agentChanged.post()
    }

    func add(_ app: AgentApp) async { await change(app) { await app.add() } }
    func remove(_ app: AgentApp) async { await change(app) { await app.remove() } }

    private func change(_ app: AgentApp, _ step: () async -> Bool) async {
        guard working.insert(app).inserted else { return }
        failed.remove(app)
        if await !step() { failed.insert(app) }
        agents[app] = await app.state()
        working.remove(app)
        // Switched off meanwhile.
        if !isOn {
            await AgentRegistration.removeOwn()
            agents[app] = await app.state()
        }
    }
}
