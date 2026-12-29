import AVFoundation
import CoreAudio
import GuBoxKit

/// Turns the microphone on only while an app uses guBOX Mic, or while the Voice page tests or
/// records. The rest of the time guBOX Voice only waits for Core Audio to say so.
@MainActor
final class VoiceController {
    private var settings = VoiceSettings.load()
    private var status = VoiceStatus()
    private var voice = SavedVoice.load()
    private var worker: VoiceWorker?
    private let player = TestPlayer()
    private let page = VoiceLivePort.Sender()
    private var test: VoiceTest?
    /// Gets the test ready to be played.
    private var preparing: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    /// guBOX Mic, when it is installed.
    private var microphone: AudioObjectID?
    private var systemWatches: [AudioWatch] = []
    private var microphoneWatch: AudioWatch?
    private var sourceWatches: [AudioWatch] = []
    private var refreshTimer: Timer?
    /// Until when the Voice page is known to be open.
    private var watchedUntil = Date.distantPast
    private var watchTimer: Timer?

    func start() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        systemWatches = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyServiceRestarted]
            .map { AudioWatch(system, $0) { [weak self] in self?.refreshSoon() } }
        refresh()
        report()
    }

    func stop() {
        worker?.stop()
        worker = nil
    }

    func reloadSettings() {
        let new = VoiceSettings.load()
        guard new != settings else { return }
        settings = new
        worker?.setLimit(new.matching)
        worker?.setNoiseStrength(new.noiseStrength)
        update()
    }

    func perform(_ command: VoiceCommand) {
        switch command {
        case .watch: return watch()
        case .requestMicrophone:
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                report()
                update()
            }
            return
        case .skipTone:
            worker?.skipTone()
            return
        case .record:
            forgetTest()
            status.problem = nil
            status.isRecording = true
        case .cancelRecording: status.isRecording = false
        case .forgetVoice:
            // A test was compared with this voice.
            forgetTest()
            status.isRecording = false
            // Stays known when the file is still there: it would be back after a restart.
            if (try? SavedVoice.delete()) != nil { voice = nil }
        case .test:
            forgetTest()
            status.problem = nil
            status.isTesting = true
        case .stopTest: finishTest()
        case .playTest: playTest()
        case .stopPlaying:
            preparing?.cancel()
            player.stop()
            status.isPlaying = false
        case .forgetTest: forgetTest()
        }
        watch()
        update()
    }

    // MARK: - The Voice page

    private func watch() {
        watchedUntil = Date().addingTimeInterval(8)
        worker?.setWatched(true)
        report()
        guard watchTimer == nil else { return }
        watchTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.checkWatched() }
        }
    }

    private func checkWatched() {
        guard watchedUntil < Date() else { return }
        watchTimer?.invalidate()
        watchTimer = nil
        forgetTest()
        status.isRecording = false
        update()
    }

    // MARK: - The test

    private func finishTest() {
        guard status.isTesting else { return }
        status.isTesting = false
        guard let sound = worker?.finishTest(), sound.count > 0 else { return }
        test = sound
        status.hasTest = true
        // The microphone goes off first, or it would hear the test.
        update()
        playTest()
    }

    private func playTest() {
        guard let test else { return }
        // With the settings of now, to compare them on the same sound.
        let limit = settings.onlyMyVoice ? Float(settings.matching) : nil, noise = settings.reducesNoise ? settings.noiseStrength : nil
        status.isPlaying = true
        preparing?.cancel()
        preparing = Task {
            let sound = await Task.detached { TestPlayer.wave(test.sound(limit: limit, noise: noise)) }.value
            guard !Task.isCancelled else { return }
            status.isPlaying = player.play(sound) { [weak self] in
                self?.status.isPlaying = false
                self?.report()
            }
            report()
        }
    }

    private func forgetTest() {
        preparing?.cancel()
        player.stop()
        test = nil
        status.isTesting = false
        status.hasTest = false
        status.isPlaying = false
    }

    private func report() {
        status.microphone = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
        status.hasVoice = voice != nil
        status.tones = voice?.prints.count ?? 0
        if status != VoiceStatus.load() { status.report() }
    }

    // MARK: - Devices

    /// Core Audio often reports several changes at once, and needs a moment after a restart.
    private func refreshSoon() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in
            MainActor.assumeIsolated { [weak self] in self?.refresh() }
        }
    }

    private func refresh() {
        let found = AudioInputs.device(AudioInputs.guBoxMic)
        if found != microphone {
            microphoneWatch?.stop()
            microphone = found
            microphoneWatch = found.map { device in
                AudioWatch(device, kAudioDevicePropertyDeviceIsRunningSomewhere) { [weak self] in self?.update() }
            }
        }
        update()
    }

    /// Starts, changes or stops the listening to match what is wanted now.
    private func update() {
        status.isInUse = microphone.map(AudioInputs.isRunning) ?? false
        defer { report() }
        let isAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        guard isAllowed, status.isInUse || status.isTesting || status.isRecording else { return rest() }
        guard let source = AudioInputs.source(settings.microphone) else {
            status.problem = .noMicrophone
            return rest()
        }
        if status.problem == .noMicrophone { status.problem = nil }
        let job: VoiceWorker.Job = status.isRecording ? .record : settings.onlyMyVoice ? .only(voice?.prints ?? []) : .everyone
        if worker?.job != job || worker?.device != source || worker?.reducesNoise != settings.reducesNoise || sourceChanged {
            sourceChanged = false
            worker?.stop()
            listen(to: source, job: job)
        }
        worker?.setWatched(watchedUntil > Date())
        if status.isTesting { worker?.startTest() }
        worker?.setFeeding(status.isInUse && !status.isRecording)
    }

    private var sourceChanged = false

    private func listen(to source: AudioObjectID, job: VoiceWorker.Job) {
        status.problem = nil
        sourceWatches.forEach { $0.stop() }
        sourceWatches = [kAudioDevicePropertyNominalSampleRate, kAudioDevicePropertyDeviceIsAlive].map { selector in
            AudioWatch(source, selector) { [weak self] in
                self?.sourceChanged = true
                self?.refreshSoon()
            }
        }
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "guBOX Mic is in use"
            )
        }
        let noise = settings.reducesNoise ? settings.noiseStrength : nil
        worker = VoiceWorker(device: source, job: job, limit: settings.matching, noise: noise) { event in
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.handle(event) } }
        }
    }

    private func rest() {
        worker?.stop()
        worker = nil
        sourceWatches.forEach { $0.stop() }
        sourceWatches = []
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
    }

    private func handle(_ event: VoiceWorker.Event) {
        // Something that was still on its way when the listening stopped.
        guard let worker else { return }
        switch event {
        case .live(let live):
            if watchedUntil > Date() { page.send(live) }
        case .recorded(let prints):
            guard worker.job == .record else { return }
            status.isRecording = false
            let new = SavedVoice(prints: prints)
            do {
                try new.save()
                voice = new
            } catch { status.problem = .models }
            update()
        case .testIsFull:
            finishTest()
            report()
        case .failed:
            status.problem = .models
            status.isTesting = false
            status.isRecording = false
            // Tried again when the page or an app asks for the microphone the next time.
            rest()
            report()
        }
    }
}
