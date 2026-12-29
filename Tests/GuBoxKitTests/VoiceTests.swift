import Foundation
import Testing
@testable import GuBoxKit

@Suite("Voice settings and messages")
struct VoiceKitTests {
    @Test func settingsComeBack() {
        let defaults = TestDefaults()
        #expect(VoiceSettings.load(from: defaults) == VoiceSettings())
        var settings = VoiceSettings()
        settings.microphone = "BuiltIn"
        settings.onlyMyVoice = false
        settings.reducesNoise = true
        settings.noiseStrength = 0.6
        settings.matching = 0.5
        settings.save(to: defaults)
        #expect(VoiceSettings.load(from: defaults) == settings)
        settings.microphone = nil
        settings.save(to: defaults)
        #expect(VoiceSettings.load(from: defaults).microphone == nil)
    }

    @Test func uninstallingForgetsTheSettings() {
        let defaults = TestDefaults()
        var settings = VoiceSettings(), status = VoiceStatus()
        settings.microphone = "BuiltIn"
        settings.matching = 0.5
        settings.save(to: defaults)
        status.hasVoice = true
        defaults.set(try? JSONEncoder().encode(status), forKey: VoiceStatus.key)
        VoiceSettings.forget(from: defaults)
        #expect(VoiceSettings.load(from: defaults) == VoiceSettings())
        #expect(defaults.object(forKey: VoiceStatus.key) == nil)
    }

    /// The real one would take away the user's own answer.
    @Test func tellsWhenAccessWasNotReset() async {
        #expect(await Uninstaller.resetMicrophoneAccess(of: "test.gubox.no-such-app") == false)
    }

    @MainActor
    @Test func thePageGetsWhatTheHelperSends() async throws {
        let name = "test.gubox.voice-live.\(UUID().uuidString)"
        var received: [VoiceLive] = []
        let sender = VoiceLivePort.Sender(name: name)
        sender.send(.recording(VoiceRecording(progress: 0.1)))
        let receiver = VoiceLivePort.Receiver(name: name) { received.append($0) }
        let frame = VoiceFrame(
            spectrum: Data(repeating: 200, count: VoiceFrame.bands * VoiceFrame.columns), isSpeech: true, passed: false,
            likeness: 0.25, saved: [-127, 0, 127], heard: [1, 2, 3]
        )
        sender.send(.sound(frame))
        sender.send(.recording(VoiceRecording(progress: 0.5)))
        for _ in 0..<50 where received.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(received == [.sound(frame), .recording(VoiceRecording(progress: 0.5))])
        receiver.stop()
        sender.send(.recording(VoiceRecording(progress: 0.6)))
        try await Task.sleep(for: .milliseconds(50))
        #expect(received.count == 2)
    }

    @Test func knowsWhenTheDriverIsOld() {
        #expect(VoiceDriver.state(installed: nil, bundled: 1) == .missing)
        #expect(VoiceDriver.state(installed: 1, bundled: 2) == .outdated)
        #expect(VoiceDriver.state(installed: 2, bundled: 2) == .installed)
        #expect(VoiceDriver.state(installed: 2, bundled: nil) == .installed)
    }

    /// Runs the real scripts as the user, in a temporary folder with an apostrophe in its name.
    @Test func driverScriptsInstallReplaceAndRemove() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("gubox's driver \(UUID().uuidString)")
        defer { try? files.removeItem(at: base) }
        let source = base.appendingPathComponent("new.driver"), folder = base.appendingPathComponent("HAL")
        try files.createDirectory(at: source.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try files.copyItem(atPath: "/usr/bin/true", toPath: source.appendingPathComponent("Contents/MacOS/test").path)
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "test.driver", "CFBundleExecutable": "test", "CFBundlePackageType": "BNDL"],
            format: .xml, options: 0
        ).write(to: source.appendingPathComponent("Contents/Info.plist"))
        #expect(try run("/usr/bin/codesign --force --sign - \"$1\"", source.path) == 0)
        let installed = folder.appendingPathComponent("guBOX Mic.driver")

        #expect(try run(VoiceDriver.installScript(from: source, to: folder)) == 0)
        #expect(try run(VoiceDriver.installScript(from: source, to: folder)) == 0)
        #expect(files.fileExists(atPath: installed.appendingPathComponent("Contents/Info.plist").path))
        #expect(!files.fileExists(atPath: installed.appendingPathComponent("driver").path))

        // Changed after it was signed: the one that is there stays.
        try Data("changed".utf8).write(to: source.appendingPathComponent("Contents/Info.plist"))
        #expect(try run(VoiceDriver.installScript(from: source, to: folder)) != 0)
        #expect(files.fileExists(atPath: installed.path))

        #expect(try run(VoiceDriver.removeScript(in: folder)) == 0)
        #expect(!files.fileExists(atPath: installed.path))
    }

    private func run(_ script: String, _ argument: String = "") throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh", argument]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
