import Foundation

/// Takes the microphone's sound and gives back what may pass. Everything happens on one queue.
final class VoiceFilter {
    struct Piece {
        var sound: [Float]
        /// The same moment before the filter.
        var heard: [Float]
        var isSpeech: Bool
        var passes: Bool
        var likeness: Float?
        /// The voice in it, as the model describes it.
        var print: [Float]?
        /// The saved voice it is most like.
        var closest: [Float]?
    }

    /// 256 ms at 48 kHz, as long as `SpeechDetector.chunk` at 16 kHz.
    static let chunk = SpeechDetector.chunk * 3

    private let voice: (prints: [[Float]], network: VoicePrint, detector: SpeechDetector)?
    private let isMuted: Bool
    private var gate: VoiceGate
    private let resampler = Resampler(from: MicrophoneInput.format, to: .speech)
    private var wide: [Float] = []
    private var narrow: [Float] = []
    private let reducer: NoiseReducer?
    /// The same sound as `held` and `wide`, without noise.
    private var reduced: [Float] = []
    /// Waiting for the gate to decide.
    private var held: [[Float]] = []
    private var fade = Fade()
    /// Everyone passes at once; pieces are then as short as they come.
    private let passesAll: Bool

    var limit: Float {
        get { gate.limit }
        set { gate.limit = newValue }
    }

    /// How strongly noise is reduced; does nothing when that is off.
    func setNoiseStrength(_ strength: Double) { reducer?.strength = strength }

    /// Lets everyone through. `noise` is how strongly it is reduced; nil leaves it.
    init(noise: Double? = nil) {
        voice = nil
        reducer = noise.flatMap(NoiseReducer.init)
        isMuted = false
        passesAll = true
        gate = VoiceGate(limit: 0)
    }

    /// Lets only one person through, known by any of these prints; with none, nobody.
    init(only prints: [[Float]], limit: Float, noise: Double? = nil) throws {
        reducer = prints.isEmpty ? nil : noise.flatMap(NoiseReducer.init)
        voice = prints.isEmpty ? nil : (prints, try VoicePrint(), try SpeechDetector())
        isMuted = prints.isEmpty
        passesAll = false
        gate = VoiceGate(limit: limit)
    }

    func push(_ sound: [Float]) throws -> [Piece] {
        if let reducer { reduced += reducer.push(sound) }
        if passesAll, reducer != nil {
            wide += sound
            let count = reduced.count
            guard count > 0 else { return [] }
            defer {
                wide.removeFirst(count)
                reduced = []
            }
            return [Piece(sound: reduced, heard: Array(wide.prefix(count)), isSpeech: true, passes: true)]
        }
        if passesAll { return [Piece(sound: sound, heard: sound, isSpeech: true, passes: true)] }
        if isMuted { return [Piece(sound: [Float](repeating: 0, count: sound.count), heard: sound, isSpeech: true, passes: false)] }
        guard let voice else { return [] }
        wide += sound
        narrow += resampler?.convert(sound) ?? []
        var pieces: [Piece] = []
        while narrow.count >= SpeechDetector.chunk, wide.count >= Self.chunk {
            let chunk = Array(narrow.prefix(SpeechDetector.chunk))
            narrow.removeFirst(SpeechDetector.chunk)
            held.append(Array(wide.prefix(Self.chunk)))
            wide.removeFirst(Self.chunk)
            var print: [Float]?, closest: [Float]?
            let decision = try gate.push(chunk, speech: voice.detector.speech(in: chunk)) {
                let heard = try voice.network.print(of: $0)
                print = heard
                let best = VoicePrint.closest(to: heard, in: voice.prints)
                closest = best?.print
                return best?.likeness ?? 0
            }
            guard let decision else { continue }
            let heard = held.removeFirst()
            // Voices are compared with the noise still in them, which works better. By now, the
            // noise reduction is long done with this moment.
            var clean = heard
            if reducer != nil, reduced.count >= Self.chunk {
                clean = Array(reduced.prefix(Self.chunk))
                reduced.removeFirst(Self.chunk)
            }
            let sound = fade.apply(to: clean, passes: decision.passes)
            pieces.append(Piece(sound: sound, heard: heard, isSpeech: decision.isSpeech, passes: decision.passes, likeness: decision.likeness, print: print, closest: closest))
        }
        return pieces
    }
}
