import Foundation
import GuBoxAgent
import GuBoxKit

// The MCP server. An agent such as Claude Code starts it, writes to its input and reads its
// output; it ends when the input does.

signal(SIGPIPE, SIG_IGN)
let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
let server = AgentServer(abilities: .thisMac, version: version, folder: FileManager.default.currentDirectoryPath) { data in
    try? FileHandle.standardOutput.write(contentsOf: data)
}

let (lines, input) = AsyncStream.makeStream(of: Data.self)
Thread.detachNewThread {
    var data = Data(), bytes = [UInt8](repeating: 0, count: 64 * 1024)
    while true {
        let count = read(STDIN_FILENO, &bytes, bytes.count)
        if count < 0, errno == EINTR { continue }
        guard count > 0 else { break }
        data.append(contentsOf: bytes.prefix(count))
        while let end = data.firstIndex(of: 10) {
            let line = data[data.startIndex..<end]
            if !line.isEmpty { input.yield(Data(line)) }
            data = Data(data[(end + 1)...])
        }
        // No message is this long.
        if data.count > 4 * 1024 * 1024 { break }
    }
    input.finish()
}
Task {
    for await line in lines { await server.receive(line) }
    await server.end()
    exit(0)
}
let observer = GuBoxMessage.agentChanged.observe { _ in Task { await server.toolsMayHaveChanged() } }
RunLoop.main.run()
