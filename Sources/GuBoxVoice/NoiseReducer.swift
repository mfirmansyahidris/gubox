import AVFoundation

/// Takes away what isn't a voice, with the Sound Isolation that is part of macOS: about 1.5% of
/// one core. What comes out starts where the sound started, but about 0.1 seconds later. Mono,
/// at 48 kHz.
final class NoiseReducer {
    private static let block = 512

    private let unit: AUAudioUnit
    private let render: AURenderBlock
    private let buffer: AVAudioPCMBuffer
    private var waiting: [Float] = []
    private var time = 0.0
    /// Silence that comes out before the sound does.
    private let latency: Int
    private var skipped = 0

    /// How much of the noise goes, from 0 to 1: the rest is mixed back in.
    var strength: Double {
        didSet { apply() }
    }

    /// Nil when macOS can't provide it.
    init?(strength: Double) {
        let description = AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0
        )
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.block)),
              let unit = try? AUAudioUnit(componentDescription: description) else { return nil }
        unit.maximumFramesToRender = AUAudioFrameCount(Self.block)
        do {
            try unit.inputBusses[0].setFormat(format)
            try unit.outputBusses[0].setFormat(format)
            unit.inputBusses[0].isEnabled = true
            if #available(macOS 15, *) {
                // Changes the voice itself the least; the other one is all that macOS 14 has.
                unit.parameterTree?.parameter(withAddress: AUParameterAddress(kAUSoundIsolationParam_SoundToIsolate))?
                    .value = AUValue(kAUSoundIsolationSoundType_HighQualityVoice)
            }
            try unit.allocateRenderResources()
        } catch { return nil }
        self.unit = unit
        self.buffer = buffer
        render = unit.renderBlock
        latency = Int((unit.latency * 48_000).rounded())
        self.strength = strength
        apply()
    }

    private func apply() {
        unit.parameterTree?.parameter(withAddress: AUParameterAddress(kAUSoundIsolationParam_WetDryMixPercent))?.value = AUValue(strength * 100)
    }

    deinit { unit.deallocateRenderResources() }

    /// A whole recording at once, as long as it was.
    static func reduce(_ sound: [Float], strength: Double) -> [Float] {
        guard let reducer = NoiseReducer(strength: strength) else { return sound }
        return Array(reducer.push(sound + [Float](repeating: 0, count: reducer.latency + block)).prefix(sound.count))
    }

    /// Gives back whole blocks; the rest waits for the next piece.
    func push(_ sound: [Float]) -> [Float] {
        waiting += sound
        var output: [Float] = [], start = 0
        output.reserveCapacity(waiting.count)
        while start + Self.block <= waiting.count {
            output += reduce(waiting[start..<start + Self.block])
            start += Self.block
        }
        waiting.removeFirst(start)
        let early = min(latency - skipped, output.count)
        skipped += early
        return early > 0 ? Array(output.dropFirst(early)) : output
    }

    /// The sound as it was, when macOS fails on it.
    private func reduce(_ block: ArraySlice<Float>) -> [Float] {
        var flags = AudioUnitRenderActionFlags(), stamp = AudioTimeStamp()
        stamp.mSampleTime = time
        stamp.mFlags = .sampleTimeValid
        time += Double(Self.block)
        buffer.frameLength = AVAudioFrameCount(Self.block)
        let status = render(&flags, &stamp, AUAudioFrameCount(Self.block), 0, buffer.mutableAudioBufferList) { _, _, count, _, list in
            guard let data = UnsafeMutableAudioBufferListPointer(list).first?.mData else { return kAudioUnitErr_NoConnection }
            let samples = data.assumingMemoryBound(to: Float.self)
            for index in 0..<min(Int(count), block.count) { samples[index] = block[block.startIndex + index] }
            return noErr
        }
        guard status == noErr, let data = buffer.floatChannelData?[0] else { return Array(block) }
        return Array(UnsafeBufferPointer(start: data, count: Self.block))
    }
}
