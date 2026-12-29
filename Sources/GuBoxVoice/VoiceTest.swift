import GuBoxKit

/// What a test recorded, before the filter, so that it can be played again with another limit.
struct VoiceTest: Sendable {
    private struct Piece: Sendable {
        let sound: [Float]
        let isSpeech: Bool
        let likeness: Float?
    }

    private var pieces: [Piece] = []
    private(set) var count = 0

    mutating func add(_ piece: VoiceFilter.Piece) {
        pieces.append(Piece(sound: piece.heard, isSpeech: piece.isSpeech, likeness: piece.likeness))
        count += piece.heard.count
    }

    /// What other apps would hear of it. With no limit, and where nothing was compared,
    /// everyone is heard.
    func sound(limit: Float?, noise: Double? = nil) -> [Float] {
        var all = pieces.flatMap(\.sound)
        if let noise { all = NoiseReducer.reduce(all, strength: noise) }
        guard let limit else { return all }
        var match = VoiceMatch(limit: limit), fade = Fade(), start = 0
        return pieces.flatMap { piece in
            let passes = match.passes(piece.likeness) || (piece.isSpeech && piece.likeness == nil)
            defer { start += piece.sound.count }
            return fade.apply(to: Array(all[start..<start + piece.sound.count]), passes: passes)
        }
    }
}

/// Opens and closes in about 5 ms, so that it doesn't click.
struct Fade {
    private var gain: Float = 0

    mutating func apply(to sound: [Float], passes: Bool) -> [Float] {
        sound.map { sample in
            gain += ((passes ? 1 : 0) - gain) * 0.004
            return sample * gain
        }
    }
}
