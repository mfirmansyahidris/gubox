import AVFoundation
import CoreAudio
import GuBoxKit

/// Listens to a real microphone. `hear` gets mono sound at 48 kHz on `queue`.
final class MicrophoneInput: @unchecked Sendable {
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false)!

    let device: AudioObjectID
    private var procedure: AudioDeviceIOProcID?

    init?(device: AudioObjectID, queue: DispatchQueue, hear: @escaping @Sendable ([Float]) -> Void) {
        self.device = device
        var rate = 0.0, size = UInt32(MemoryLayout<Double>.size), address = AudioInputs.address(kAudioDevicePropertyNominalSampleRate)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr, rate > 0,
              let own = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false) else { return nil }
        let resampler = rate == Self.format.sampleRate ? nil : Resampler(from: own, to: Self.format)
        let status = AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue) { _, input, _, _, _ in
            let samples = Self.mono(input)
            guard !samples.isEmpty else { return }
            hear(resampler?.convert(samples) ?? samples)
        }
        guard status == noErr, AudioDeviceStart(device, procedure) == noErr else {
            stop()
            return nil
        }
    }

    func stop() {
        guard let procedure else { return }
        AudioDeviceStop(device, procedure)
        AudioDeviceDestroyIOProcID(device, procedure)
        self.procedure = nil
    }

    deinit { stop() }

    /// The first two channels together; audio interfaces have more, for other things.
    private static func mono(_ list: UnsafePointer<AudioBufferList>) -> [Float] {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let buffer = buffers.first, let data = buffer.mData, buffer.mNumberChannels > 0 else { return [] }
        let channels = Int(buffer.mNumberChannels), used = min(channels, 2)
        let samples = data.assumingMemoryBound(to: Float.self)
        return (0..<Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels).map { frame in
            (0..<used).reduce(Float(0)) { $0 + samples[frame * channels + $1] } / Float(used)
        }
    }
}

/// Plays into guBOX Mic, through its hidden second device.
final class MicrophoneFeed: @unchecked Sendable {
    let sound = SoundQueue()
    private let device: AudioObjectID
    private var procedure: AudioDeviceIOProcID?

    init?() {
        guard let device = AudioInputs.device(AudioInputs.guBoxFeed) else { return nil }
        self.device = device
        let status = AudioDeviceCreateIOProcID(device, { _, _, _, _, output, _, sound in
            guard let sound else { return noErr }
            let queue = Unmanaged<SoundQueue>.fromOpaque(sound).takeUnretainedValue()
            for buffer in UnsafeMutableAudioBufferListPointer(output) {
                guard let data = buffer.mData else { continue }
                queue.read(into: data.assumingMemoryBound(to: Float.self), count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
            }
            return noErr
        }, Unmanaged.passUnretained(sound).toOpaque(), &procedure)
        guard status == noErr, AudioDeviceStart(device, procedure) == noErr else {
            stop()
            return nil
        }
    }

    func stop() {
        guard let procedure else { return }
        AudioDeviceStop(device, procedure)
        AudioDeviceDestroyIOProcID(device, procedure)
        self.procedure = nil
    }

    deinit { stop() }
}

/// Changes the sample rate of sound that comes in pieces.
final class Resampler {
    private let converter: AVAudioConverter

    init?(from: AVAudioFormat, to: AVAudioFormat) {
        guard let converter = AVAudioConverter(from: from, to: to) else { return nil }
        self.converter = converter
    }

    func convert(_ samples: [Float]) -> [Float] {
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        guard let input = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: AVAudioFrameCount(samples.count)),
              let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: AVAudioFrameCount(Double(samples.count) * ratio) + 64)
        else { return [] }
        input.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        nonisolated(unsafe) var isGiven = false
        nonisolated(unsafe) let piece = input
        let status = converter.convert(to: output, error: nil) { _, state in
            state.pointee = isGiven ? .noDataNow : .haveData
            defer { isGiven = true }
            return isGiven ? nil : piece
        }
        guard status != .error else { return [] }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }
}

/// Calls back on the main thread when a property of an audio object changes.
@MainActor
final class AudioWatch {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock

    init(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, changed: @escaping @MainActor @Sendable () -> Void) {
        self.object = object
        address = AudioInputs.address(selector)
        block = { _, _ in MainActor.assumeIsolated { changed() } }
        AudioObjectAddPropertyListenerBlock(object, &address, .main, block)
    }

    func stop() { AudioObjectRemovePropertyListenerBlock(object, &address, .main, block) }
}

extension AVAudioFormat {
    /// What both models listen to.
    static let speech = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
}
