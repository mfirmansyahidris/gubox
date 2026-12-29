import Foundation
import GuBoxKit

/// Does the listening away from the main thread: microphone in, filter, guBOX Mic out. The
/// models are loaded only while it runs.
final class VoiceWorker: @unchecked Sendable {
    enum Job: Equatable, Sendable {
        /// Lets one person through, or nobody when there are no prints.
        case only([[Float]])
        case everyone
        case record
    }

    enum Event: Sendable {
        case live(VoiceLive)
        case recorded([[Float]])
        /// The test is as long as it can be.
        case testIsFull
        case failed
    }

    let device: UInt32
    let job: Job
    let reducesNoise: Bool
    private let queue = DispatchQueue(label: "guBOX Voice", qos: .userInteractive)
    private let tell: @Sendable (Event) -> Void
    private var input: MicrophoneInput?
    private var feed: MicrophoneFeed?
    private var filter: VoiceFilter?
    private var recorder: VoiceRecorder?
    private var isStopped = false
    /// Nil when no test runs.
    private var test: VoiceTest?
    /// Made only while the Voice page shows it.
    private var spectrum: Spectrum?
    /// What was heard since the page was last told.
    private var pending: [Float] = []

    init(device: UInt32, job: Job, limit: Double, noise: Double?, tell: @escaping @Sendable (Event) -> Void) {
        self.device = device
        self.job = job
        reducesNoise = noise != nil
        self.tell = tell
        queue.async { self.start(limit: Float(limit), noise: noise) }
    }

    private func start(limit: Float, noise: Double?) {
        guard !isStopped else { return }
        do {
            switch job {
            case .only(let prints): filter = try VoiceFilter(only: prints, limit: limit, noise: noise)
            case .everyone: filter = VoiceFilter(noise: noise)
            case .record: recorder = try VoiceRecorder()
            }
        } catch { return tell(.failed) }
        // The microphone has its own queue, so that the models never keep Core Audio waiting.
        input = MicrophoneInput(device: device, queue: DispatchQueue(label: "guBOX Voice input", qos: .userInteractive)) { [weak self] sound in
            guard let self else { return }
            queue.async { self.hear(sound) }
        }
        if input == nil { tell(.failed) }
    }

    /// Plays into guBOX Mic only while an app listens to it.
    func setFeeding(_ isFeeding: Bool) {
        queue.async { [self] in
            guard !isStopped, isFeeding != (feed != nil) else { return }
            feed?.stop()
            feed = isFeeding ? MicrophoneFeed() : nil
        }
    }

    func skipTone() {
        queue.async { [self] in
            guard !isStopped, let recorder else { return }
            recorder.skip()
            tell(.live(.recording(recorder.recording)))
            do { try finishRecording() } catch { tell(.failed) }
        }
    }

    private func finishRecording() throws {
        guard let recorder, recorder.isDone else { return }
        self.recorder = nil
        tell(.recorded(try recorder.finish()))
    }

    /// Keeps what is heard, from now on.
    func startTest() { queue.async { self.test = self.test ?? VoiceTest() } }

    /// What was heard since `startTest`.
    func finishTest() -> VoiceTest {
        queue.sync {
            // The filter still holds the last moment; silence pushes it out.
            let rest = job == .everyone ? [] : (try? filter?.push([Float](repeating: 0, count: VoiceFilter.chunk * (VoiceGate.after + 1)))) ?? []
            defer { test = nil }
            var all = test ?? VoiceTest()
            rest.forEach { all.add($0) }
            return all
        }
    }

    /// The Voice page is open.
    func setWatched(_ isWatched: Bool) {
        queue.async { [self] in
            guard isWatched != (spectrum != nil) else { return }
            spectrum = isWatched ? Spectrum() : nil
            pending = []
        }
    }

    func setLimit(_ limit: Double) { queue.async { self.filter?.limit = Float(limit) } }

    func setNoiseStrength(_ strength: Double) { queue.async { self.filter?.setNoiseStrength(strength) } }

    /// Returns once the microphone is off.
    func stop() {
        queue.sync {
            isStopped = true
            input?.stop()
            feed?.stop()
            (input, feed, filter, recorder) = (nil, nil, nil, nil)
        }
    }

    private func hear(_ sound: [Float]) {
        guard !isStopped else { return }
        do {
            if let recorder {
                guard try recorder.push(sound) else { return }
                tell(.live(.recording(recorder.recording)))
                return try finishRecording()
            }
            for piece in try filter?.push(sound) ?? [] {
                feed?.sound.write(piece.sound, isSilent: !piece.passes)
                if let count = test?.count, count < TestPlayer.limit {
                    test?.add(piece)
                    if count + piece.heard.count >= TestPlayer.limit { tell(.testIsFull) }
                }
                show(piece)
            }
        } catch {
            isStopped = true
            input?.stop()
            feed?.stop()
            tell(.failed)
        }
    }

    private func show(_ piece: VoiceFilter.Piece) {
        guard let spectrum else { return }
        pending += piece.heard
        guard pending.count >= VoiceFilter.chunk else { return }
        var frame = VoiceFrame(
            spectrum: spectrum.columns(of: pending), isSpeech: piece.isSpeech, passed: piece.passes, likeness: piece.likeness.map(Double.init)
        )
        if let print = piece.print, let closest = piece.closest {
            frame.saved = VoicePrint.features(of: closest)
            frame.heard = VoicePrint.features(of: print)
        }
        pending = []
        tell(.live(.sound(frame)))
    }
}
