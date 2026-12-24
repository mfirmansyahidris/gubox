import Foundation
import Testing
@testable import GuBoxClean

/// Stands in for `launchctl`, in the form macOS 26 prints.
private final class FakeTool: @unchecked Sendable {
    var off: Set<String> = []
    var loaded: [(pid: Int, label: String, parent: String?)] = []
    var refuses = false
    private(set) var changes: [[String]] = []

    func run(_ arguments: [String]) -> (status: Int32, text: String) {
        switch arguments[0] {
        case "print-disabled":
            return (0, "\tdisabled services = {\n" + off.map { "\t\t\"\($0)\" => disabled\n" }.joined() + "\t\t\"com.on.App\" => enabled\n\t}\n")
        case "print" where arguments[1] == "gui/501":
            let lines = loaded.map { "\t\t   \($0.pid)   (pe) \t\($0.label)\n" }.joined()
            return (0, "gui/501 = {\n\ttype = login\n\tservices = {\n\(lines)\t}\n\tunmanaged processes = {\n\t\t 1 2 com.not.this\n\t}\n}")
        case "print":
            guard let parent = loaded.first(where: { arguments[1] == "gui/501/" + $0.label })?.parent else { return (0, "\tpath = /x\n") }
            return (0, "x = {\n\tmanaged_by = com.apple.xpc.ServiceManagement\n\tprogram identifier = x (mode: 1)\n\tparent bundle identifier = \(parent)\n}")
        default:
            changes.append(arguments)
            if refuses { return (1, "") }
            let label = String(arguments[1].dropFirst("gui/501/".count))
            if arguments[0] == "disable" { off.insert(label) } else { off.remove(label) }
            return (0, "")
        }
    }
}

@Suite struct StartupScannerTests {
    private let files: Library
    private let tool = FakeTool()

    init() throws { files = try Library("Apps/Docker.app/a", "Library/tool") }

    private func job(_ path: String, _ values: [String: Any]) throws {
        let url = files.url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0).write(to: url)
    }

    private var scanner: StartupScanner {
        let docker = InstalledApps.App(id: "com.docker.docker", name: "Docker", url: files.url.appendingPathComponent("Apps/Docker.app"))
        let tool = tool
        return StartupScanner(home: files.url, root: files.url.appendingPathComponent("root"), apps: InstalledApps(apps: [docker]), own: "io.github.me.gubox", user: 501) { tool.run($0) }
    }

    @Test func tellsWhoseEachPartIs() throws {
        try job("Library/LaunchAgents/com.tool.timer.plist", ["Label": "com.tool.timer", "Program": files.url.path + "/Library/tool", "StartInterval": 60])
        try job("Library/LaunchAgents/com.gone.agent.plist", ["Label": "com.gone.agent", "ProgramArguments": ["/nowhere/Gone.app/Contents/a"], "RunAtLoad": true])
        try job("Library/LaunchAgents/empty.plist", ["Label": ""])
        try job("root/Library/LaunchDaemons/com.vpn.one.plist", ["Label": "com.vpn.one", "Program": "/Applications/VPN.app/Contents/a", "KeepAlive": true])
        try job("root/Library/LaunchDaemons/com.vpn.two.plist", ["Label": "com.vpn.two", "Program": "/Applications/VPN.app/Contents/b"])
        tool.loaded = [(42, "com.docker.helper", "com.docker.docker"), (0, "com.old.Launcher", "com.old.HiddenBar"), (7, "com.apple.thing", nil),
                       (8, "application.com.x.1", nil), (9, "com.docker.docker.ShipIt", nil), (3, "io.github.me.gubox.bar", "io.github.me.gubox")]
        let items = scanner.scan()
        #expect(items.map(\.name) == ["Docker", "Gone", "HiddenBar", "Tool", "VPN"])
        #expect(items.map(\.group) == [.apps, .left, .left, .apps, .everyone])
        #expect(items.map(\.kind) == [.login, .login, .login, .schedule, .background])
        #expect(items.map(\.isRunning) == [true, false, false, false, false])
        #expect(items.last?.labels == ["com.vpn.one", "com.vpn.two"])
        #expect(!items.contains { !$0.isOn })
    }

    @Test func switchesOffAndOnAgain() throws {
        tool.loaded = [(42, "com.docker.helper", "com.docker.docker")]
        let item = try #require(scanner.scan().first)
        #expect(scanner.set(item, isOn: false))
        #expect(tool.changes == [["disable", "gui/501/com.docker.helper"]])
        #expect(scanner.scan().first?.isOn == false)
        // After the next login macOS no longer says whose it is.
        tool.loaded = []
        #expect(scanner.scan().isEmpty)
        let known = try #require(scanner.scan(names: ["com.docker.helper": "Docker"]).first)
        #expect(known.name == "Docker" && !known.isOn)
        #expect(scanner.set(known, isOn: true) && tool.off.isEmpty)
    }

    @Test func saysWhenMacOSRefuses() throws {
        tool.loaded = [(42, "com.docker.helper", "com.docker.docker")]
        tool.refuses = true
        let item = try #require(scanner.scan().first)
        #expect(!scanner.set(item, isOn: false))
    }

    @Test func leavesWhatRunsForEveryone() throws {
        try job("root/Library/LaunchAgents/com.vpn.one.plist", ["Label": "com.vpn.one", "Program": "/a"])
        let item = try #require(scanner.scan().first)
        #expect(item.group == .everyone && !scanner.set(item, isOn: false) && tool.changes.isEmpty)
    }

    @Test func readsNothingFromAnUnknownForm() {
        #expect(StartupScanner.services(in: "something else").isEmpty)
        #expect(StartupScanner.off(in: "\"com.a.b\" => true\n\"com.a.c\" => false\nnoise") == ["com.a.b"])
    }
}
