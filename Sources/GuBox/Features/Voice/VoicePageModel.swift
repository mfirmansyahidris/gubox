import AppKit
import CoreAudio
import GuBoxKit
import Observation

/// What the Voice page shows: the helper's reports, and whether guBOX Mic is installed.
@MainActor
@Observable
final class VoicePageModel {
    struct Entry: Identifiable {
        let id: Int
        let frame: VoiceFrame
    }

    private(set) var status = VoiceStatus.load()
    private(set) var driver = VoiceDriver.state
    private(set) var microphones = AudioInputs.all()
    /// The newest last.
    private(set) var frames: [Entry] = []
    /// The last one that was compared with the saved voice.
    private(set) var compared: VoiceFrame?
    private(set) var recording = VoiceRecording()
    /// The password dialog is open, or macOS starts its sound again.
    private(set) var isChangingDriver = false
    private(set) var driverFailed = false

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var receiver: VoiceLivePort.Receiver?
    /// About 12 seconds of frames.
    static let shown = 48

    var isReady: Bool { status.microphone == .allowed && driver == .installed && status.hasVoice }
    var isLive: Bool { status.isInUse || status.isTesting }

    /// While the page is on screen.
    func appear() {
        refresh()
        observers = [
            GuBoxMessage.voiceStatusChanged.observe { [weak self] _ in self?.readStatus() }
        ]
        receiver = VoiceLivePort.Receiver { [weak self] in self?.add($0) }
        watching = Task {
            while !Task.isCancelled {
                VoiceCommand.watch.send()
                refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func disappear() {
        watching?.cancel()
        watching = nil
        observers.forEach(DistributedNotificationCenter.default().removeObserver)
        observers = []
        receiver?.stop()
        receiver = nil
        if status.isTesting || status.hasTest { VoiceCommand.forgetTest.send() }
        if status.isRecording { VoiceCommand.cancelRecording.send() }
    }

    func changeDriver() async {
        isChangingDriver = true
        driverFailed = !(await VoiceDriver.install.run())
        refresh()
        isChangingDriver = false
    }

    /// After a test, as it would have gone with this limit: what Play again plays.
    func frames(limit: Double) -> [Entry] {
        guard !isLive else { return frames }
        var match = VoiceMatch(limit: Float(limit))
        return frames.map { entry in
            guard entry.frame.likeness != nil || !entry.frame.isSpeech else { return entry }
            var frame = entry.frame
            frame.passed = match.passes(frame.likeness.map(Float.init))
            return Entry(id: entry.id, frame: frame)
        }
    }

    func startTest() {
        frames = []
        VoiceCommand.test.send()
    }

    func startRecording() {
        recording = VoiceRecording()
        VoiceCommand.record.send()
    }

    private func refresh() {
        let driver = VoiceDriver.state, microphones = AudioInputs.all()
        if driver != self.driver { self.driver = driver }
        if microphones != self.microphones { self.microphones = microphones }
        readStatus()
    }

    private func readStatus() {
        let new = VoiceStatus.load()
        guard new != status else { return }
        status = new
        if !isLive, !status.hasTest { frames = [] }
    }

    private func add(_ live: VoiceLive) {
        switch live {
        case .recording(let recording): self.recording = recording
        case .sound(let frame):
            count += 1
            frames.append(Entry(id: count, frame: frame))
            if frames.count > Self.shown { frames.removeFirst() }
            if !frame.saved.isEmpty { compared = frame }
        }
    }
}
