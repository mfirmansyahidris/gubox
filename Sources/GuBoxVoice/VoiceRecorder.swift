import Foundation
import GuBoxKit

/// Collects speech tone after tone. Only speech in the tone that is asked for counts.
struct ToneCollector {
    /// 6 seconds of speech for each tone, without the pauses.
    static let needed = 6 * 16_000

    private(set) var tone: VoiceTone? = .normal
    private(set) var speech: [VoiceTone: [Float]] = [:]
    private var finished: [VoiceTone] = []
    /// Every pitch of the normal voice; its median is what the others are measured from.
    private var normal: [Float] = []
    /// The last few, as one alone is often wrong.
    private var recent: [Float] = []
    private var offset: Double?

    var recording: VoiceRecording {
        let tone = tone ?? .lower
        return VoiceRecording(
            tone: tone, progress: min(1, Double(speech[tone]?.count ?? 0) / Double(Self.needed)), offset: offset, finished: finished
        )
    }

    /// A piece of speech and its pitch; nil in a pause.
    mutating func add(_ sound: [Float]?, pitch: Float?) {
        guard let tone else { return }
        guard let sound else {
            recent = []
            offset = nil
            return
        }
        if let pitch {
            recent = recent.suffix(2) + [pitch]
            if tone == .normal { normal.append(pitch) }
        }
        guard !recent.isEmpty, !normal.isEmpty else { return }
        let now = 12 * Double(log2(Pitch.median(recent) / Pitch.median(normal)))
        offset = now
        // The normal voice is whatever it is.
        guard tone == .normal || tone.range.contains(now) else { return }
        speech[tone, default: []] += sound
        if speech[tone, default: []].count >= Self.needed {
            finished.append(tone)
            next()
        }
    }

    /// Goes on without this tone. The normal one is always needed.
    mutating func skip() {
        guard let tone, tone != .normal else { return }
        speech[tone] = nil
        next()
    }

    private mutating func next() {
        tone = tone.flatMap { VoiceTone(rawValue: $0.rawValue + 1) }
        recent = []
        offset = nil
    }
}

/// Records the user's voice, to know it later.
final class VoiceRecorder {
    private let detector: SpeechDetector
    private let resampler = Resampler(from: MicrophoneInput.format, to: .speech)
    private var waiting: [Float] = []
    private var tones = ToneCollector()

    init() throws { detector = try SpeechDetector() }

    var recording: VoiceRecording { tones.recording }
    var isDone: Bool { tones.tone == nil }

    func skip() { tones.skip() }

    /// True when there is something new to show.
    func push(_ sound: [Float]) throws -> Bool {
        waiting += resampler?.convert(sound) ?? []
        var isNew = false
        while waiting.count >= SpeechDetector.chunk, !isDone {
            let chunk = Array(waiting.prefix(SpeechDetector.chunk))
            waiting.removeFirst(SpeechDetector.chunk)
            let isSpeech = try detector.speech(in: chunk) > VoiceGate.speech
            tones.add(isSpeech ? chunk : nil, pitch: isSpeech ? Pitch.of(chunk) : nil)
            isNew = true
        }
        return isNew
    }

    /// One print for each tone, the normal one first.
    func finish() throws -> [[Float]] {
        let network = try VoicePrint()
        return try VoiceTone.allCases.compactMap { tone in try tones.speech[tone].map { try network.print(ofRecording: $0) } }
    }
}
