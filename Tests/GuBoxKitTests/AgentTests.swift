import Foundation
import Testing
@testable import GuBoxKit

@MainActor
struct AgentTests {
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("gubox-\(UUID().uuidString.prefix(8)).sock")

    @Test func everythingIsOffAtFirst() {
        let defaults = UserDefaults(suiteName: "gubox.agent.\(UUID().uuidString)")!
        #expect(AgentTool.allCases.allSatisfy { !$0.isOffered(in: defaults, hasNotch: true) })
        AgentAccess.set(true, in: defaults)
        #expect(!AgentAccess.isOn(in: defaults), "Not without the MCP page")
        GuBoxPage.agent.setAdded(true, in: defaults)
        #expect(Set(AgentTool.allCases.filter { $0.isOffered(in: defaults, hasNotch: true) }) == [.alert, .question, .shelf, .awake, .figures, .disk])
        #expect(Set(AgentTool.allCases.filter { $0.isOffered(in: defaults, hasNotch: false) }) == [.figures, .disk])
        AgentTool.connections.set(true, in: defaults)
        AgentTool.disk.set(false, in: defaults)
        #expect(Set(AgentTool.allCases.filter { $0.isOffered(in: defaults, hasNotch: false) }) == [.figures, .connections])
    }

    @Test func answersOverThePrivateSocket() async throws {
        let listener = try #require(AgentListener(at: url) { $0.answer(.done("got \($0.request.tool.rawValue)")) })
        defer { listener.stop() }
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        #expect(await AgentClient.ask(.awake(minutes: 5, owner: "a"), at: url, seconds: 5) == .done("got awake"))
    }

    @Test func aQuestionGoesAwayWithItsAsker() async throws {
        var calls: [AgentListener.Call] = [], gone = 0
        let listener = try #require(AgentListener(at: url) { call in
            call.onGone = { gone += 1 }
            calls.append(call)
        })
        defer { listener.stop() }
        let url = url
        let task = Task { await AgentClient.ask(.question(title: "Go?", choices: ["Yes"], source: "x"), at: url, seconds: 30) }
        while calls.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        #expect(await task.value == nil)
        for _ in 0..<100 where gone == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(gone == 1)
        // Too late, and harmless.
        calls[0].answer(.done("Yes"))
    }

    @Test func nobodyListens() async throws {
        #expect(await AgentClient.ask(.connections(app: nil), at: url, seconds: 1) == nil)
        let listener = try #require(AgentListener(at: url) { _ in })
        #expect(await AgentClient.ask(.connections(app: nil), at: url, seconds: 1) == nil)
        listener.stop()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func readsClaudesList() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(AgentRegistration.registered(in: file) == nil)
        try Data(#"{"mcpServers":{"gubox":{"command":"/a/GuBoxMCP","args":[]}}}"#.utf8).write(to: file)
        #expect(AgentRegistration.registered(in: file) == "/a/GuBoxMCP")
        #expect(AgentRegistration.setup.contains("\"mcpServers\""))
    }
}
