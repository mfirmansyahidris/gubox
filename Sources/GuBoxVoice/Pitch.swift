import Accelerate

/// How high a voice is, in hertz: how often its waves repeat. Sound is at 16 kHz.
enum Pitch {
    private static let window = 640
    /// 70 to 500 Hz.
    private static let lags = 32...228

    /// Nil when nothing in it repeats, as in a pause or a long "s".
    static func of(_ sound: [Float]) -> Float? {
        let found = stride(from: 0, through: sound.count - window - lags.upperBound, by: window).compactMap { pitch(at: $0, in: sound) }
        return found.isEmpty ? nil : median(found)
    }

    static func median(_ values: [Float]) -> Float { values.sorted()[values.count / 2] }

    private static func pitch(at start: Int, in sound: [Float]) -> Float? {
        let piece = sound[start..<start + window], energy = vDSP.sumOfSquares(piece)
        // Quieter than about -50 dB.
        guard energy > Float(window) * 1e-5 else { return nil }
        let alike = lags.map { lag -> Float in
            let later = sound[start + lag..<start + lag + window]
            return vDSP.dot(piece, later) / (energy * vDSP.sumOfSquares(later) + 1e-12).squareRoot()
        }
        guard let best = alike.max(), best > 0.6 else { return nil }
        // Waves that repeat also repeat every second time: the first good one counts.
        for index in 1..<alike.count - 1 where alike[index] > best * 0.9 && alike[index] >= alike[index - 1] && alike[index] >= alike[index + 1] {
            return 16_000 / Float(lags.lowerBound + index)
        }
        return nil
    }
}
