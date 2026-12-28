import AVFoundation
import Testing
@testable import GuBoxNotch

/// `count` samples as macOS sends them: the Mac's sound with each channel in its own buffer,
/// the microphone's with one channel.
func soundPiece(_ channels: [Float], count: Int) throws -> CMSampleBuffer {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Double(SoundMixer.rate), channels: AVAudioChannelCount(channels.count)))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
    buffer.frameLength = AVAudioFrameCount(count)
    for (channel, value) in channels.enumerated() {
        for index in 0..<count { buffer.floatChannelData![channel][index] = value }
    }
    return try sampleBuffer(of: buffer)
}

private func sampleBuffer(of buffer: AVAudioPCMBuffer) throws -> CMSampleBuffer {
    let format = buffer.format, count = Int(buffer.frameLength)
    var sound: CMSampleBuffer?
    var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(format.sampleRate)), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
    CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription,
                         sampleCount: count, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sound)
    let made = try #require(sound)
    #expect(CMSampleBufferSetDataBufferFromAudioBufferList(made, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: buffer.audioBufferList) == noErr)
    return made
}

@Suite("Sound of a recording")
struct SoundMixerTests {
    private let origin = CMTime(value: 100, timescale: 1)

    private func time(_ samples: Int) -> CMTime { origin + CMTime(value: CMTimeValue(samples), timescale: CMTimeScale(SoundMixer.rate)) }

    private func samples(_ sound: CMSampleBuffer?) throws -> [Float] {
        try #require(sound).dataBuffer!.dataBytes().withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    @Test func bothAreHeardAtTheirTime() throws {
        let mixer = try #require(SoundMixer(from: origin, for: RecordSound(mac: true, microphone: true)))
        mixer.add(try soundPiece([0.25, 0.5], count: 3000), at: time(0), from: .mac)
        // The other one may come late.
        #expect(mixer.take() == nil)
        mixer.add(try soundPiece([0.125], count: 2000), at: time(1000), from: .microphone)
        let mixed = mixer.take()
        let sound = try samples(mixed)
        #expect(mixed?.presentationTimeStamp == origin && sound.count == 6000)
        #expect(sound[0] == 0.25 && sound[1] == 0.5 && sound[1998] == 0.25)
        #expect(sound[2000] == 0.375 && sound[2001] == 0.625 && sound[5999] == 0.625)
    }

    @Test func piecesFollowEachOther() throws {
        let mixer = try #require(SoundMixer(from: origin, for: RecordSound(mac: true)))
        // Half of it before the video starts, then a time that is a little off, then a real gap.
        mixer.add(try soundPiece([0.5, 0.5], count: 2000), at: time(-1000), from: .mac)
        mixer.add(try soundPiece([0.25, 0.25], count: 1000), at: time(1040), from: .mac)
        mixer.add(try soundPiece([0.125, 0.125], count: 1000), at: time(1960), from: .mac)
        mixer.add(try soundPiece([1, 1], count: 1000), at: time(5000), from: .mac)
        let sound = try samples(mixer.take())
        #expect(sound.count == 12000)
        #expect(sound[1998] == 0.5 && sound[2000] == 0.25 && sound[3998] == 0.25 && sound[4000] == 0.125 && sound[5998] == 0.125)
        #expect(sound[6000] == 0 && sound[9998] == 0 && sound[10000] == 1)
    }

    @Test func aSilentSourceIsNotWaitedForLong() throws {
        let mixer = try #require(SoundMixer(from: origin, for: RecordSound(mac: true, microphone: true)))
        mixer.add(try soundPiece([0.5, 0.5], count: 48_000), at: time(0), from: .mac)
        #expect(try samples(mixer.take()).count == 48_000)
        // Late for what was handed out: only the rest of it.
        mixer.add(try soundPiece([0.25], count: 30_000), at: time(0), from: .microphone)
        let rest = try samples(mixer.take(until: time(40_000)))
        #expect(rest.count == 32_000 && rest[0] == 0.75 && rest[11_998] == 0.75 && rest[12_000] == 0.5)
        #expect(mixer.take(until: time(40_000)) == nil)
    }

    /// 16-bit sound at 44.1 kHz with the channels in turn, and three microphones at 96 kHz.
    @Test func anyFormatIsHeard() throws {
        for (rate, channels) in [(44_100.0, 2), (96_000, 3), (16_000, 1)] {
            let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | UInt32(channels)))
            let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, interleaved: true, channelLayout: layout)
            let mixer = try #require(SoundMixer(from: origin, for: RecordSound(microphone: true)))
            // One second, in pieces of a tenth.
            for part in 0..<10 {
                let count = Int(rate / 10), buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
                buffer.frameLength = AVAudioFrameCount(count)
                for index in 0..<count * channels { buffer.int16ChannelData![0][index] = index % channels == 0 ? 16_384 : 8192 }
                mixer.add(try sampleBuffer(of: buffer), at: time(part * 4800), from: .microphone)
            }
            let sound = try samples(mixer.take())
            #expect(abs(sound.count - 96_000) < 600, "\(rate)")
            #expect(abs(sound[48_000] - 0.5) < 0.01 && abs(sound[48_001] - (channels == 2 ? 0.25 : 0.5)) < 0.01, "\(rate)")
            // Nothing missing between the pieces.
            #expect(sound[2000..<90_000].allSatisfy { $0 > 0.2 }, "\(rate)")
        }
    }

    @Test func neverLouderThanTheMost() throws {
        let mixer = try #require(SoundMixer(from: origin, for: RecordSound(mac: true, microphone: true)))
        mixer.add(try soundPiece([0.75, -0.75], count: 2000), at: time(0), from: .mac)
        mixer.add(try soundPiece([0.75], count: 2000), at: time(0), from: .microphone)
        let sound = try samples(mixer.take())
        #expect(sound[0] == 1 && sound[1] == 0)
        #expect(SoundMixer(from: origin, for: RecordSound()) == nil)
    }
}
