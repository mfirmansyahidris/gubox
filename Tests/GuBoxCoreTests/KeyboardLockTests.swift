import Foundation
import Testing
@testable import GuBoxCore

/// Runs the lock's script with a stand-in for `hidutil` that writes down what it was asked,
/// so no keyboard is turned off.
@Suite("Keyboard lock")
struct KeyboardLockTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)")
    private var log: URL { folder.appendingPathComponent("log") }
    private let own = [BuiltInKeyboard.Remap(key: 0x7_0000_0039, types: 0x7_0000_0029)]

    private func script(seconds: Int, restoring map: [BuiltInKeyboard.Remap] = []) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let hidutil = folder.appendingPathComponent("hidutil")
        try "#!/bin/sh\necho \"$5\" >> '\(log.path)'\n".write(to: hidutil, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hidutil.path)
        return KeyboardLock.script(seconds: seconds, restoring: map, hidutil: hidutil.path)
    }

    /// How many keys each call set, once there are `count` calls, or after ten seconds.
    private func calls(_ count: Int) async throws -> [Int] {
        var lines: [Substring] = []
        for _ in 0..<200 {
            // Only whole lines: the last one may still be on its way.
            lines = Array(((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: false).dropLast())
            if lines.count >= count { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        return try lines.map { line in
            let set = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: [[String: NSNumber]]]
            return try #require(set?["UserKeyMapping"]).count
        }
    }

    private var all: Int { BuiltInKeyboard.lockedMap.count }

    @Test("Unlocks by itself when the time is up")
    func timesOut() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let start = Date()
        let lock = try #require(KeyboardLock(script: script(seconds: 1)) {})
        #expect(try await calls(2) == [all, 0])
        #expect(Date().timeIntervalSince(start) > 0.9)
        withExtendedLifetime(lock) {}
    }

    @Test("Unlocks at once when asked, back to the user's own map")
    func unlocks() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let start = Date()
        let lock = try #require(KeyboardLock(script: script(seconds: 60, restoring: own)) {})
        #expect(try await calls(1) == [all])
        lock.unlock()
        #expect(try await calls(2) == [all, 1])
        #expect(Date().timeIntervalSince(start) < 30)
    }

    @Test("Unlocks when the app is gone, even if a child of it is not")
    func appGone() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var lock = try KeyboardLock(script: script(seconds: 60)) {}
        #expect(lock != nil)
        #expect(try await calls(1) == [all])
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["8"]
        try child.run()
        defer { child.terminate() }
        lock = nil
        #expect(try await calls(2) == [all, 0])
    }

    @Test("Unlocks when its shell is told to stop, as when logging out")
    func shellStopped() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", try script(seconds: 60)]
        let input = Pipe()
        shell.standardInput = input
        try shell.run()
        #expect(try await calls(1) == [all])
        shell.terminate()
        #expect(try await calls(2) == [all, 0])
        try await shell.finished()
        withExtendedLifetime(input) {}
    }

    /// Only reads. The answers depend on the Mac; that nothing crashes does not.
    @Test("Reads the built-in keyboard over and over")
    func reads() {
        for _ in 0..<20 { #expect(BuiltInKeyboard.map.isEmpty || BuiltInKeyboard.exists) }
    }

    @Test("Covers letters, modifiers and the top row, each once")
    func keys() {
        let keys = BuiltInKeyboard.lockedMap.map(\.key)
        #expect(Set(keys).count == keys.count)
        // A, Escape, Command, F1, Fn, volume up.
        #expect(Set([0x7_0000_0004, 0x7_0000_0029, 0x7_0000_00E3, 0x7_0000_003A, 0xFF_0000_0003, 0xC_0000_00E9]).isSubset(of: keys))
    }
}
