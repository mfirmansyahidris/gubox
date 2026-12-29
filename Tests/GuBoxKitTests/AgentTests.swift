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
        #expect(AgentApp.claude.registered(in: file) == nil)
        try Data(#"{"mcpServers":{"gubox":{"command":"/a/GuBoxMCP","args":[]}}}"#.utf8).write(to: file)
        #expect(AgentApp.claude.registered(in: file) == "/a/GuBoxMCP")
        #expect(AgentRegistration.setup.contains("\"mcpServers\""))
    }

    @Test func readsCodexsList() {
        let others = "model = \"x\"\n[mcp_servers.other]\ncommand = \"/other\"\n"
        #expect(AgentApp.command(inTOML: others) == nil)
        #expect(AgentApp.command(inTOML: others + "[mcp_servers.gubox]\nenabled = true\ncommand = \"/a \\\"b\\\"/GuBoxMCP\"\n") == "/a \"b\"/GuBoxMCP")
        #expect(AgentApp.command(inTOML: "[mcp_servers.\"gubox\"]\r\ncommand = '/a/GuBoxMCP'\r\n[x]\n") == "/a/GuBoxMCP")
        #expect(AgentApp.command(inTOML: "[mcp_servers.gubox.env]\ncommand = \"/no\"") == nil)
    }

    @Test func changesOnlyItsOwnEntryForAntigravity() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: folder) }
        let file = folder.appendingPathComponent("config/mcp_config.json")
        func mode() throws -> Int? { try files.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int }

        #expect(AgentApp.write(nil, to: file) && !files.fileExists(atPath: file.path), "Nothing to take out")
        #expect(AgentApp.write("/a/GuBoxMCP", to: file))
        #expect(AgentApp.antigravity.registered(in: file) == "/a/GuBoxMCP")
        #expect(try mode() == 0o600)

        // Antigravity starts with an empty file.
        try Data().write(to: file)
        #expect(AgentApp.write("/a/GuBoxMCP", to: file))

        try Data(#"{"mcpServers":{"other":{"command":"x","env":{"KEY":"1"}}},"more":[1,true]}"#.utf8).write(to: file)
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let before = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary
        #expect(AgentApp.write("/b/GuBoxMCP", to: file))
        #expect(AgentApp.antigravity.registered(in: file) == "/b/GuBoxMCP")
        #expect(try mode() == 0o644)
        #expect(AgentApp.write(nil, to: file))
        #expect(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary == before)

        // With a comment, for example.
        let odd = Data("{ // mine\n}".utf8)
        try odd.write(to: file)
        #expect(!AgentApp.write("/b/GuBoxMCP", to: file))
        #expect(try Data(contentsOf: file) == odd)
        #expect(try files.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).count == 1)
    }
}
