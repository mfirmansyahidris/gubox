import GuBoxKit

/// Decides for every 256 ms of sound whether it is the user, by what is heard from a little
/// before to a little after it. That "after" is why the sound comes out late.
struct VoiceGate {
    /// Chunks before and after the one decided on. More of them mix up people who take turns.
    static let before = 1
    static let after = 2
    /// From here on the detector is taken to hear speech.
    static let speech: Float = 0.4

    struct Decision: Equatable {
        var isSpeech: Bool
        var passes: Bool
        /// Nil in a pause.
        var likeness: Float?
    }

    var limit: Float {
        get { match.limit }
        set { match.limit = newValue }
    }

    private var match: VoiceMatch
    private var line: [(chunk: [Float], speech: Float)] = []

    init(limit: Float) { match = VoiceMatch(limit: limit) }

    /// Takes the next chunk and decides on the one `after` steps earlier; nil at the start.
    /// `likeness` compares speech with the user's voice.
    mutating func push(_ chunk: [Float], speech: Float, likeness: ([Float]) throws -> Float) rethrows -> Decision? {
        line.append((chunk, speech))
        if line.count > Self.before + 1 + Self.after { line.removeFirst() }
        let index = line.count - 1 - Self.after
        guard index >= 0 else { return nil }
        // A word often starts or ends in a chunk that is mostly silence.
        guard line[max(0, index - 1)...index + 1].contains(where: { $0.speech > Self.speech }) else {
            return Decision(isSpeech: false, passes: match.passes(nil))
        }
        let heard = line.filter { $0.speech > Self.speech }.flatMap(\.chunk)
        let result = try likeness(heard)
        return Decision(isSpeech: true, passes: match.passes(result), likeness: result)
    }
}
