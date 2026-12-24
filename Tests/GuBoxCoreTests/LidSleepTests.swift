import Foundation
import Testing
@testable import GuBoxCore

/// Runs the script that normally runs as root, with a stand-in for `pmset` that writes down
/// what it was asked.
@Suite("Lid sleep switch")
struct LidSleepTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lid-\(UUID().uuidString)")
    private var log: URL { folder.appendingPathComponent("log") }

    private func start(_ helper: LidSleepSwitch) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pmset = folder.appendingPathComponent("pmset")
        try "#!/bin/sh\necho \"$*\" >> '\(log.path)'\n".write(to: pmset, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pmset.path)
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", LidSleepSwitch.script(id: helper.id, pmset: pmset.path)]
        try shell.run()
        try await shell.finished()
        #expect(shell.terminationStatus == 0)
        helper.scriptReturned()
    }

    /// The log once it has `count` lines, or what it has after ten seconds: a busy Mac is slow.
    private func calls(_ count: Int) async throws -> [String] {
        var lines: [String] = []
        for _ in 0..<200 {
            // Only whole lines: the last one may still be on its way.
            lines = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
            if lines.count >= count { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        return lines
    }

    @Test("Follows on and off, and puts the setting back when closed")
    func followsAndRestores() async throws {
        let helper = try #require(LidSleepSwitch())
        try await start(helper)
        defer { try? FileManager.default.removeItem(at: folder) }
        helper.set(true)
        #expect(try await calls(1) == ["-a disablesleep 1"])
        helper.set(false)
        helper.set(true)
        helper.close()
        #expect(try await calls(4) == ["-a disablesleep 1", "-a disablesleep 0", "-a disablesleep 1", "-a disablesleep 0"])
    }

    @Test("Puts the setting back when the app is gone, even if a child of it is not")
    func restoresWithoutTheApp() async throws {
        var helper = LidSleepSwitch()
        try await start(#require(helper))
        defer { try? FileManager.default.removeItem(at: folder) }
        helper?.set(true)
        #expect(try await calls(1) == ["-a disablesleep 1"])
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["5"]
        try child.run()
        defer { child.terminate() }
        helper = nil
        #expect(try await calls(2) == ["-a disablesleep 1", "-a disablesleep 0"])
    }

    @Test("Does nothing if the app is gone before it starts")
    func missesThePipe() async throws {
        let helper = try #require(LidSleepSwitch())
        let script = LidSleepSwitch.script(id: helper.id, pmset: "/usr/bin/false")
        helper.close()
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", script]
        shell.standardError = FileHandle.nullDevice
        try shell.run()
        try await shell.finished()
        #expect(shell.terminationStatus != 0)
    }
}

extension Process {
    /// `waitUntilExit` sometimes never returns while other tests run beside it.
    func finished() async throws {
        while isRunning { try await Task.sleep(for: .milliseconds(20)) }
    }
}
