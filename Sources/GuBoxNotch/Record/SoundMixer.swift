import AVFoundation

/// What a recording lets hear.
struct RecordSound: Equatable {
    var mac = false
    var microphone = false
    var isOn: Bool { mac || microphone }
}

/// Puts the Mac's sound and the microphone together in one track, each part at the time it
/// was heard: players and chat apps play only the first track of a video.
final class SoundMixer {
    enum Source { case mac, microphone }

    static let rate = 48_000
    private static let channels = 2
    /// How long one source waits for the other, which may have gone silent.
    private static let patience = rate / 2

    private let origin: CMTime
    private let sources: Int
    /// Not handed out yet, left and right in turn. It starts at `start`, in samples from the origin.
    private var mixed: [Float] = []
    private var start = 0
    /// Up to where each source was heard.
    private var ends: [Source: Int] = [:]
    private let format: CMAudioFormatDescription
    private var converters: [Source: AVAudioConverter] = [:]

    /// `origin` is where the video starts; what was heard before it is left out.
    init?(from origin: CMTime, for sound: RecordSound) {
        self.origin = origin
        sources = (sound.mac ? 1 : 0) + (sound.microphone ? 1 : 0)
        var description = AudioStreamBasicDescription(
            mSampleRate: Double(Self.rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1,
            mBytesPerFrame: 8, mChannelsPerFrame: UInt32(Self.channels), mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                       magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        guard sources > 0, let format else { return nil }
        self.format = format
    }

    private func place(of time: CMTime) -> Int { Int(((time - origin).seconds * Double(Self.rate)).rounded()) }

    /// Adds a piece of sound, in whatever format it comes.
    func add(_ sound: CMSampleBuffer, at time: CMTime, from source: Source) {
        guard let piece = converted(sound, from: source), let samples = piece.floatChannelData else { return }
        let count = Int(piece.frameLength), end = ends[source]
        var first = place(of: time)
        // Right after the piece before it, but for a real gap: the times are not exact.
        if let end, abs(first - end) < Self.rate / 50 { first = end }
        // Never twice at the same time, nor before what was handed out.
        let skipped = max(0, start - first, (end ?? first) - first)
        guard skipped < count else { return }
        let needed = (first + count - start) * Self.channels
        if needed > mixed.count { mixed.append(contentsOf: repeatElement(0, count: needed - mixed.count)) }
        let offset = (first - start) * Self.channels
        for channel in 0..<Self.channels {
            // One channel is heard on both sides.
            let heard = samples[min(channel, Int(piece.format.channelCount) - 1)]
            for index in skipped..<count { mixed[offset + index * Self.channels + channel] += heard[index] }
        }
        ends[source] = first + count
    }

    /// As 32-bit sound at 48 kHz with each channel in its own buffer. The Mac's sound comes like
    /// that; a microphone has a format of its own.
    private func converted(_ sound: CMSampleBuffer, from source: Source) -> AVAudioPCMBuffer? {
        guard let description = sound.formatDescription, sound.numSamples > 0 else { return nil }
        let format = AVAudioFormat(cmAudioFormatDescription: description), count = AVAudioFrameCount(sound.numSamples)
        guard let piece = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return nil }
        piece.frameLength = count
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sound, at: 0, frameCount: Int32(count), into: piece.mutableAudioBufferList) == noErr else { return nil }
        if format.isStandard, Int(format.sampleRate) == Self.rate { return piece }

        if converters[source]?.inputFormat != format {
            guard let wanted = AVAudioFormat(standardFormatWithSampleRate: Double(Self.rate), channels: format.channelCount == 2 ? 2 : 1),
                  let converter = AVAudioConverter(from: format, to: wanted) else { return nil }
            // A row of microphones: the first is enough.
            if format.channelCount > 2 { converter.channelMap = [0] }
            converters[source] = converter
        }
        guard let converter = converters[source],
              let result = AVAudioPCMBuffer(pcmFormat: converter.outputFormat,
                                            frameCapacity: AVAudioFrameCount(Double(count) * Double(Self.rate) / format.sampleRate) + 64) else { return nil }
        // The converter asks for it before `convert` returns.
        nonisolated(unsafe) let given = piece
        nonisolated(unsafe) var isGiven = false
        let status = converter.convert(to: result, error: nil) { _, status in
            status.pointee = isGiven ? .noDataNow : .haveData
            defer { isGiven = true }
            return isGiven ? nil : given
        }
        return status == .error || result.frameLength == 0 ? nil : result
    }

    /// What every source was heard for, or what has waited too long; at the end of the
    /// recording, everything up to it. Nil when that is little or nothing.
    func take(until end: CMTime? = nil) -> CMSampleBuffer? {
        guard let latest = ends.values.max(), let earliest = ends.values.min() else { return nil }
        let ready = end.map { min(latest, place(of: $0)) }
            ?? (ends.count == sources ? max(earliest, latest - Self.patience) : latest - Self.patience)
        let count = ready - start
        guard count >= (end == nil ? 1024 : 1) else { return nil }
        let size = count * Self.channels
        // Two loud sounds at once can be louder than the most there is.
        var samples = mixed.prefix(size).map { min(1, max(-1, $0)) }
        mixed.removeFirst(size)
        let time = origin + CMTime(value: CMTimeValue(start), timescale: CMTimeScale(Self.rate))
        start = ready

        let bytes = size * MemoryLayout<Float>.size
        var block: CMBlockBuffer?, sound: CMSampleBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &block)
        guard let block, CMBlockBufferReplaceDataBytes(with: &samples, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) == noErr else { return nil }
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: count, presentationTimeStamp: time,
            packetDescriptions: nil, sampleBufferOut: &sound)
        return sound
    }
}
