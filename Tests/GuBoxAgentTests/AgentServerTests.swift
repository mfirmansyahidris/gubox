import Foundation
import Testing
@testable import GuBoxAgent
@testable import GuBoxKit

private actor Box {
    var asked: [AgentRequest] = []
    func add(_ request: AgentRequest) { asked.append(request) }
}

private final class Output: @unchecked Sendable {
    private let lock = NSLock()
    private var messages: [JSON] = []
    func add(_ data: Data) { lock.withLock { messages.append(try! JSONDecoder().decode(JSON.self, from: data)) } }
    var all: [JSON] { lock.withLock { messages } }

    /// The answer to request `id`.
    func answer(_ id: Int) async -> JSON? {
        for _ in 0..<200 {
            if let found = all.first(where: { $0["id"] == .int(id) }) { return found }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }
}

struct AgentServerTests {
    private let output = Output(), box = Box()

    private func server(_ tools: Set<AgentTool> = Set(AgentTool.allCases), reply: AgentReply? = .done("ok"), slow: Bool = false) -> AgentServer {
        AgentServer(abilities: AgentAbilities(
            offered: { tools },
            ask: { [box] request, _ in
                await box.add(request)
                if slow { try? await Task.sleep(for: .seconds(30)) }
                return reply
            },
            figures: { "CPU: 5%" }, diskUsage: { $0 ?? "all" }, cleanable: { "caches" }
        ), version: "1", folder: "/work/my-project", send: { [output] in output.add($0) })
    }

    private func call(_ id: Int, _ name: String, _ arguments: String = "{}") -> Data {
        Data(#"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"\#(name)","arguments":\#(arguments)}}"#.utf8)
    }

    private func initialize(_ version: String) -> Data {
        Data(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"\#(version)","capabilities":{},"clientInfo":{"name":"claude-code","version":"2"}}}"#.utf8)
    }

    private func isError(_ answer: JSON?) -> Bool? { answer?["result"]?["isError"].map { $0 == true } }
    private func text(_ answer: JSON?) -> String? { answer?["result"]?["content"]?.array?.first?["text"]?.string }

    @Test func agreesOnAVersion() async {
        let server = server()
        await server.receive(initialize("2025-06-18"))
        #expect(await output.answer(0)?["result"]?["protocolVersion"] == "2025-06-18")
        let other = self.server()
        await other.receive(initialize("1999-01-01"))
        #expect(output.all.last?["result"]?["protocolVersion"] == "2025-11-25")
    }

    @Test func listsOnlyWhatIsOffered() async {
        let server = server([.figures, .disk])
        await server.receive(Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#.utf8))
        let names = await output.answer(1)?["result"]?["tools"]?.array?.compactMap { $0["name"]?.string }
        #expect(names == ["mac_figures", "disk_usage", "cleanable_files"])
        await server.receive(call(2, "show_alert", #"{"title":"Done"}"#))
        #expect(isError(await output.answer(2)) == true)
        #expect(await box.asked.isEmpty)
    }

    @Test func alertNamesTheAgentAndProject() async {
        let server = server()
        await server.receive(initialize("2025-06-18"))
        await server.receive(call(1, "show_alert", #"{"title":" Tests passed ","level":"good"}"#))
        #expect(isError(await output.answer(1)) == false)
        #expect(await box.asked == [.alert(title: "Tests passed", level: "good", source: "Claude Code, my-project")])
    }

    @Test(arguments: [
        ("show_alert", #"{"title":""}"#), ("show_alert", "{}"), ("ask_question", #"{"question":"Go?","choices":[]}"#),
        ("ask_question", #"{"question":"Go?","choices":["a","b","c","d"]}"#), ("ask_question", #"{"question":"Go?","choices":["a","a"]}"#),
        ("ask_question", #"{"question":"Go?","choices":["A choice that is too long"]}"#), ("add_to_file_shelf", #"{"paths":["relative.txt"]}"#),
        ("add_to_file_shelf", #"{"paths":["/no/such/file"]}"#), ("keep_awake", #"{"minutes":241}"#), ("keep_awake", #"{"minutes":-1}"#), ("keep_awake", "{}")
    ])
    func refusesWrongArguments(name: String, arguments: String) async {
        let server = server()
        await server.receive(call(1, name, arguments))
        #expect(isError(await output.answer(1)) == true)
        #expect(await box.asked.isEmpty)
    }

    @Test func saysWhenTheNotchIsNotThere() async {
        let server = server(reply: nil)
        await server.receive(call(1, "keep_awake", #"{"minutes":30}"#))
        #expect(text(await output.answer(1))?.contains("isn't running") == true)
        await server.receive(call(2, "ask_question", #"{"question":"Go?","choices":["Yes"]}"#))
        #expect(text(await output.answer(2))?.contains("No answer") == true)
        // Nothing was kept awake, so nothing is let go.
        await server.end()
        #expect(await box.asked.count == 2)
    }

    @Test func letsTheMacSleepAtTheEnd() async {
        let server = server()
        await server.receive(call(1, "keep_awake", #"{"minutes":30}"#))
        _ = await output.answer(1)
        await server.end()
        guard case .awake(minutes: nil, _) = await box.asked.last else { Issue.record("not let go"); return }
    }

    @Test func cancelledCallsGetNoAnswerAndOthersGoOn() async throws {
        let server = server(slow: true)
        await server.receive(call(1, "ask_question", #"{"question":"Go?","choices":["Yes","No"]}"#))
        await server.receive(call(2, "mac_figures"))
        #expect(text(await output.answer(2)) == "CPU: 5%")
        await server.receive(Data(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}"#.utf8))
        try await Task.sleep(for: .milliseconds(100))
        #expect(!output.all.contains { $0["id"] == 1 })
    }

    @Test func answersNonsense() async {
        let server = server()
        await server.receive(Data("nonsense".utf8))
        #expect(output.all.last?["error"]?["code"] == .int(-32700))
        await server.receive(Data(#"{"jsonrpc":"2.0","id":"x","method":"no/such"}"#.utf8))
        #expect(output.all.last?["error"]?["code"] == .int(-32601))
        #expect(output.all.last?["id"] == "x")
        let count = output.all.count
        await server.receive(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
        #expect(output.all.count == count)
    }
}
