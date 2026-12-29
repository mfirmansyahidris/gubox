import CoreML
import Foundation

/// Speech or not, 256 ms at a time: Silero VAD. Mono, at 16 kHz.
final class SpeechDetector {
    static let chunk = 4096
    private static let context = 64

    private let network: MLModel
    private let sound: MLMultiArray
    private var last = [Float](repeating: 0, count: context)
    private var hidden: MLMultiArray
    private var cell: MLMultiArray

    init() throws {
        guard let url = Bundle.main.url(forResource: "speech", withExtension: "mlmodelc") else { throw CocoaError(.fileNoSuchFile) }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        network = try MLModel(contentsOf: url, configuration: configuration)
        sound = try MLMultiArray(shape: [1, NSNumber(value: Self.context + Self.chunk)], dataType: .float32)
        hidden = try MLMultiArray(shape: [1, 128], dataType: .float32)
        cell = try MLMultiArray(shape: [1, 128], dataType: .float32)
        for index in 0..<128 {
            hidden[index] = 0
            cell[index] = 0
        }
    }

    /// How sure it is, from 0 to 1. Expects the chunks in order.
    func speech(in chunk: [Float]) throws -> Float {
        sound.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in
            for index in 0..<Self.context { buffer[index] = last[index] }
            for index in 0..<Self.chunk { buffer[Self.context + index] = chunk[index] }
        }
        last = Array(chunk.suffix(Self.context))
        let output = try network.prediction(from: MLDictionaryFeatureProvider(
            dictionary: ["audio_input": sound, "hidden_state": hidden, "cell_state": cell]
        ))
        guard let speech = output.featureValue(for: "vad_output")?.multiArrayValue,
              let hidden = output.featureValue(for: "new_hidden_state")?.multiArrayValue,
              let cell = output.featureValue(for: "new_cell_state")?.multiArrayValue else { throw CocoaError(.coderInvalidValue) }
        self.hidden = hidden
        self.cell = cell
        return speech[0].floatValue
    }
}
