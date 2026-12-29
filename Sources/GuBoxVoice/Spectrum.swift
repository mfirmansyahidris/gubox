import Accelerate
import Foundation
import GuBoxKit

/// Which tones are in the sound, for the picture on the Voice page. Sound is at 48 kHz.
final class Spectrum {
    /// One column: 32 ms.
    static let step = VoiceFilter.chunk / VoiceFrame.columns
    private static let size = 2048
    /// Shown from quiet to loud, in decibels below full loudness.
    private static let range: ClosedRange<Float> = -75 ... -20

    private let transform = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: step, isHalfWindow: false)
    private let bands: [Range<Int>]

    init() {
        // Spaced as the ear hears them, from 80 Hz to 8 kHz.
        func mel(_ hertz: Double) -> Double { 2595 * log10(1 + hertz / 700) }
        let low = mel(80), high = mel(8000)
        let edges = (0...VoiceFrame.bands).map { index in
            let hertz = 700 * (pow(10, (low + (high - low) * Double(index) / Double(VoiceFrame.bands)) / 2595) - 1)
            return Int((hertz * Double(Self.size) / 48_000).rounded())
        }
        bands = zip(edges, edges.dropFirst()).map { $0..<max($0 + 1, $1) }
    }

    deinit { vDSP_destroy_fftsetup(transform) }

    /// Column after column, each from low to high, from 0 to 255.
    func columns(of sound: [Float]) -> Data {
        var data = Data()
        for start in stride(from: 0, through: sound.count - Self.step, by: Self.step) {
            let power = power(of: vDSP.multiply(sound[start..<start + Self.step], window))
            for band in bands {
                let loudness = 10 * log10(max(power[band].max() ?? 0, 1e-12))
                let share = (loudness - Self.range.lowerBound) / (Self.range.upperBound - Self.range.lowerBound)
                data.append(UInt8(max(0, min(1, share)) * 255))
            }
        }
        return data
    }

    /// 1 for a tone at full loudness.
    private func power(of samples: [Float]) -> [Float] {
        let half = Self.size / 2
        let padded = samples + [Float](repeating: 0, count: Self.size - samples.count)
        var real = [Float](repeating: 0, count: half), imaginary = real, power = real
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                padded.withUnsafeBytes {
                    vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half))
                }
                vDSP_fft_zrip(transform, &split, 1, 11, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(half))
            }
        }
        let full = Float(Self.step) / 2
        return vDSP.divide(power, full * full)
    }
}
