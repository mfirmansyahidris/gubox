import CoreML
import Foundation
import GuBoxKit

/// Turns speech into 256 numbers that are alike for the same person: WeSpeaker's ResNet34,
/// cut down by `Scripts/shrink-voice-model.py` to one voice and 1.6 seconds at a time.
/// About 8 ms of one core each time. Sound is mono, at 16 kHz.
final class VoicePrint {
    /// What the model takes at once.
    static let window = 25_840
    static let size = 256
    /// Says which model a saved voice belongs to.
    static let model = "wespeaker-resnet34-1.6s"

    private let network: MLModel
    private let sound: MLMultiArray
    private let input: MLDictionaryFeatureProvider

    init() throws {
        guard let url = Bundle.main.url(forResource: "voiceprint", withExtension: "mlmodelc") else { throw CocoaError(.fileNoSuchFile) }
        let configuration = MLModelConfiguration()
        // The GPU would take four times the memory.
        configuration.computeUnits = .cpuOnly
        network = try MLModel(contentsOf: url, configuration: configuration)
        sound = try MLMultiArray(shape: [1, NSNumber(value: Self.window)], dataType: .float32)
        let mask = try MLMultiArray(shape: [1, 160], dataType: .float32)
        for index in 0..<mask.count { mask[index] = 1 }
        input = try MLDictionaryFeatureProvider(dictionary: ["waveform": sound, "mask": mask])
    }

    /// Shorter sound is repeated to fill the window; silence there would change the result.
    func print(of samples: [Float]) throws -> [Float] {
        guard !samples.isEmpty else { return [Float](repeating: 0, count: Self.size) }
        sound.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in
            for index in 0..<Self.window { buffer[index] = samples[index % samples.count] }
        }
        let output = try network.prediction(from: input)
        guard let values = output.featureValue(for: "embedding")?.multiArrayValue else { throw CocoaError(.coderInvalidValue) }
        return Self.unit((0..<Self.size).map { values[$0].floatValue })
    }

    /// One print for a whole recording: the average of a piece per second.
    func print(ofRecording samples: [Float]) throws -> [Float] {
        var sum = [Float](repeating: 0, count: Self.size)
        for start in stride(from: 0, through: samples.count - Self.window, by: 16_000) {
            for (index, value) in try print(of: Array(samples[start..<start + Self.window])).enumerated() { sum[index] += value }
        }
        return Self.unit(sum)
    }

    /// 1 for the same voice, around 0 for a very different one.
    static func likeness(_ a: [Float], _ b: [Float]) -> Float {
        zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// Fewer numbers, to look at: each stands for four next to each other.
    static func features(of print: [Float]) -> [Int8] {
        let group = size / VoiceFrame.features
        return stride(from: 0, to: size, by: group).map { start in
            // Most are below 0.25, as together they have a length of 1.
            Int8(max(-1, min(1, print[start..<start + group].reduce(0, +) * 4)) * 127)
        }
    }

    /// The saved print that is most like this one. Nil when there are none.
    static func closest(to heard: [Float], in saved: [[Float]]) -> (print: [Float], likeness: Float)? {
        saved.map { ($0, likeness(heard, $0)) }.max { $0.1 < $1.1 }
    }

    private static func unit(_ values: [Float]) -> [Float] {
        let length = max(values.reduce(0) { $0 + $1 * $1 }.squareRoot(), 1e-9)
        return values.map { $0 / length }
    }
}
