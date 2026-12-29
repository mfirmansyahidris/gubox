import AVFoundation
import Foundation
import GuBoxKit
import Testing
@testable import GuBoxVoice

@Suite("Voice gate")
struct VoiceGateTests {
    /// Chunks of one repeated value: 1 is the user, 0.1 someone else, 0 silence.
    private func decisions(_ values: [Float], limit: Float = 0.45) -> [VoiceGate.Decision] {
        var gate = VoiceGate(limit: limit)
        return values.compactMap { value in
            gate.push([value], speech: value > 0 ? 1 : 0) { heard in heard.reduce(0, +) / Float(heard.count) }
        }
    }

    @Test func decidesLaterByTwoChunks() {
        #expect(decisions([1, 1]).isEmpty)
        #expect(decisions([1, 1, 1]).count == 1)
    }

    @Test func letsOnlyTheUserThrough() {
        #expect(decisions([1, 1, 1, 1, 1]).allSatisfy { $0.passes })
        #expect(decisions([0.1, 0.1, 0.1, 0.1, 0.1]).allSatisfy { !$0.passes && $0.isSpeech })
    }

    @Test func isMutedInSilence() {
        let result = decisions([0, 0, 0, 0, 0])
        #expect(result.count == 3)
        #expect(result.allSatisfy { !$0.passes && !$0.isSpeech })
    }

    @Test func keepsTheChunksAroundAWord() {
        #expect(decisions([0, 0, 1, 0, 0, 0, 0]).map(\.passes) == [false, true, true, true, false])
    }

    @Test func staysOpenForASlightlyWeakerMatch() {
        #expect(decisions([1, 1, 1, 0.42, 0.42, 0.42, 0.42, 0.42]).last?.passes == true)
        #expect(decisions([0.42, 0.42, 0.42, 0.42, 0.42]).last?.passes == false)
    }
}

@Suite("Sound for guBOX Mic")
struct SoundQueueTests {
    private func read(_ queue: SoundQueue, _ count: Int) -> [Float] {
        var output = [Float](repeating: 9, count: count)
        output.withUnsafeMutableBufferPointer { queue.read(into: $0.baseAddress!, count: count) }
        return output
    }

    @Test func startsWithTheCushionAndKeepsTheOrder() {
        let queue = SoundQueue()
        queue.write([1, 2, 3], isSilent: false)
        let output = read(queue, SoundQueue.cushion + 3)
        #expect(output.prefix(SoundQueue.cushion).allSatisfy { $0 == 0 })
        #expect(output.suffix(3) == [1, 2, 3])
    }

    @Test func isSilentWhenNothingCame() {
        #expect(read(SoundQueue(), 4) == [0, 0, 0, 0])
    }

    @Test func staysInOrderAroundTheEndOfItsMemory() {
        let queue = SoundQueue()
        var next: Float = 0, expected: Float = 0
        queue.write([], isSilent: false)
        _ = read(queue, SoundQueue.cushion - 100)
        for _ in 0..<40 {
            queue.write((0..<12_000).map { _ in next += 1; return next }, isSilent: false)
            for value in read(queue, 12_000) where value != 0 {
                expected += 1
                #expect(value == expected)
            }
        }
        #expect(expected > 400_000)
    }

    @Test func doesNotFallBehind() {
        let queue = SoundQueue()
        for _ in 0..<50 { queue.write([Float](repeating: 0, count: 12_288), isSilent: true) }
        #expect(queue.count < 12_288 * 2 + SoundQueue.cushion * 2)
    }
}

@Suite("Saved voice")
struct SavedVoiceTests {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("gubox-voice-\(UUID().uuidString)/voice.json")

    @Test func comesBackAndOnlyTheUserMayReadIt() throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        #expect(SavedVoice.load(from: file) == nil)
        let voice = SavedVoice(prints: [[Float](repeating: 0.5, count: VoicePrint.size)])
        try voice.save(to: file)
        #expect(SavedVoice.load(from: file) == voice)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
    }

    @Test func readsAVoiceSavedBeforeThereWereTones() throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old: [String: Any] = ["model": VoicePrint.model, "print": [Double](repeating: 0.5, count: VoicePrint.size)]
        try JSONSerialization.data(withJSONObject: old).write(to: file)
        var voice = try #require(SavedVoice.load(from: file))
        #expect(voice.prints.count == 1)
        voice.prints.append([Float](repeating: 0.25, count: VoicePrint.size))
        try voice.save(to: file)
        #expect(SavedVoice.load(from: file)?.prints.count == 2)
    }

    @Test func canBeDeleted() throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try SavedVoice(prints: [[Float](repeating: 0.5, count: VoicePrint.size)]).save(to: file)
        try SavedVoice.delete(file)
        #expect(SavedVoice.load(from: file) == nil)
        // Nothing there is fine too.
        try SavedVoice.delete(file)
    }

    @Test func eitherOfTwoPrintsWillDo() throws {
        let best = try #require(VoicePrint.closest(to: [0, 1], in: [[1, 0], [0.6, 0.8]]))
        #expect(best.print == [0.6, 0.8])
        #expect(best.likeness == 0.8)
        #expect(VoicePrint.closest(to: [0, 1], in: []) == nil)
    }

    @Test func isNotUsedWithAnotherModel() throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try SavedVoice(model: "other", prints: [[Float](repeating: 0.5, count: VoicePrint.size)]).save(to: file)
        #expect(SavedVoice.load(from: file) == nil)
    }
}

@Suite("Everyone and nobody")
struct VoiceFilterTests {
    @Test func everyoneHasNoDelay() throws {
        let pieces = try VoiceFilter().push([0.5, -0.8])
        #expect(pieces.first?.sound == [0.5, -0.8])
        #expect(pieces.first?.heard == [0.5, -0.8])
    }

    @Test func nobodyPassesWithoutASavedVoice() throws {
        let pieces = try VoiceFilter(only: [], limit: 0.45).push([0.5, -0.8])
        #expect(pieces.first?.sound == [0, 0])
        #expect(pieces.first?.passes == false)
    }
}

@Suite("Test playback")
struct TestPlayerTests {
    @Test func theTestIsAPlayableFile() throws {
        let data = TestPlayer.wave([Float](repeating: 0.5, count: 48_000) + [2, -2])
        let player = try AVAudioPlayer(data: data)
        #expect(player.numberOfChannels == 1)
        #expect(player.format.sampleRate == 48_000)
        #expect(abs(player.duration - 1) < 0.001)
        #expect(data.count == 44 + 48_002 * 2)
    }
}

@Suite("What the page shows")
struct VoicePictureTests {
    private func tone(_ hertz: Float) -> [UInt8] {
        let sound = (0..<VoiceFilter.chunk).map { 0.1 * sin(2 * .pi * hertz * Float($0) / 48_000) }
        return Array(Spectrum().columns(of: sound))
    }

    @Test func aHigherToneIsHigherInTheSpectrum() throws {
        var last = -1
        for hertz: Float in [200, 1000, 4000] {
            let picture = tone(hertz)
            #expect(picture.count == VoiceFrame.bands * VoiceFrame.columns)
            let column = picture[VoiceFrame.bands..<2 * VoiceFrame.bands]
            let loudest = try #require(column.indices.max { column[$0] < column[$1] }) - VoiceFrame.bands
            #expect(loudest > last)
            #expect(column.filter { $0 > 200 }.count < 8)
            last = loudest
        }
    }

    @Test func silenceIsEmpty() {
        #expect(Spectrum().columns(of: [Float](repeating: 0, count: VoiceFilter.chunk)).allSatisfy { $0 == 0 })
    }

    @Test func aVoiceIsShownInFewerNumbers() {
        let print = [Float](repeating: 0.05, count: 128) + [Float](repeating: -1, count: 128)
        let features = VoicePrint.features(of: print)
        #expect(features.count == VoiceFrame.features)
        #expect(features.first ?? 0 > 0)
        #expect(features.last == -127)
    }
}

@Suite("Playing a test again")
struct VoiceTestTests {
    private func test(_ likeness: [Float?]) -> VoiceTest {
        var test = VoiceTest()
        for value in likeness {
            let sound = [Float](repeating: 0.5, count: VoiceFilter.chunk)
            // Rejected while it was recorded, whatever the likeness.
            test.add(VoiceFilter.Piece(
                sound: [Float](repeating: 0, count: sound.count), heard: sound, isSpeech: value != nil, passes: false, likeness: value
            ))
        }
        return test
    }

    /// Whether the end of each piece can be heard.
    private func heard(_ test: VoiceTest, limit: Float?) -> [Bool] {
        let sound = test.sound(limit: limit)
        return stride(from: VoiceFilter.chunk - 1, to: sound.count, by: VoiceFilter.chunk).map { sound[$0] > 0.4 }
    }

    @Test func aLowerLimitBringsBackWhatWasRejected() {
        let test = test([0.7, 0.35, nil, 0.35, 0.1])
        #expect(heard(test, limit: 0.45) == [true, false, false, false, false])
        #expect(heard(test, limit: 0.3) == [true, true, false, true, false])
        #expect(heard(test, limit: 0.6) == [true, false, false, false, false])
        #expect(heard(test, limit: nil) == [true, true, true, true, true])
    }

    @Test func soundsTheSameAsTheFilterWithTheSameLimit() {
        let values: [Float] = [0.7, 0.42, 0.35, 0.42, 0.5]
        var match = VoiceMatch(limit: 0.45)
        #expect(heard(test(values), limit: 0.45) == values.map { match.passes($0) })
        #expect(heard(test(values), limit: 0.45) == [true, true, false, false, true])
    }
}

@Suite("Noise reduction")
struct NoiseReducerTests {
    private let noise = (0..<96_000).map { _ in Float.random(in: -0.05...0.05) }

    /// Loudness of the second half, once it has settled.
    private func loudness(_ sound: [Float]) -> Float {
        let end = sound.suffix(sound.count / 2)
        return (end.reduce(0) { $0 + $1 * $1 } / Float(end.count)).squareRoot()
    }

    @Test func noiseGetsQuieterAndTheLengthStays() {
        let sound = NoiseReducer.reduce(noise, strength: 1)
        #expect(sound.count == noise.count)
        #expect(loudness(sound) < loudness(noise) / 3)
    }

    /// What is mixed back in has to be as late as the rest, or there would be an echo.
    @Test func withNoStrengthTheSoundIsAsItWas() {
        let sound = NoiseReducer.reduce(noise, strength: 0)
        let difference = zip(sound, noise).map { $0 - $1 }
        #expect(loudness(difference) < loudness(noise) / 10)
    }

    @Test func strengthSetsHowMuchNoiseGoes() {
        let levels = [0, 0.25, 0.5, 0.75, 1].map { loudness(NoiseReducer.reduce(noise, strength: $0)) / loudness(noise) }
        print("noise left:", levels)
        #expect(levels == levels.sorted(by: >))
        #expect(levels[2] > 0.3 && levels[2] < 0.7)
    }

    @Test func strengthCanChangeWhileItRuns() throws {
        let reducer = try #require(NoiseReducer(strength: 1))
        let quiet = loudness(reducer.push(noise))
        reducer.strength = 0
        #expect(loudness(reducer.push(noise)) > quiet * 2)
    }

    @Test func everyoneCanPassWithoutNoise() throws {
        let filter = VoiceFilter(noise: 1)
        var pieces: [VoiceFilter.Piece] = []
        for start in stride(from: 0, to: noise.count, by: 1000) { pieces += try filter.push(Array(noise[start..<start + 1000])) }
        let heard = pieces.flatMap(\.heard), sound = pieces.flatMap(\.sound)
        #expect(sound.count == heard.count)
        #expect(heard == Array(noise.prefix(heard.count)))
        // Never more than 0.15 seconds behind.
        #expect(noise.count - heard.count < 7_200)
        #expect(loudness(sound) < loudness(heard) / 3)
    }
}

@Suite("Recording in tones")
struct ToneTests {
    /// Something like a voice: a tone with weaker ones above it.
    private func voice(_ hertz: Float) -> [Float] {
        (0..<SpeechDetector.chunk).map { index in
            (1...8).reduce(Float(0)) { $0 + 0.1 / Float($1) * sin(2 * .pi * hertz * Float($1) * Float(index) / 16_000) }
        }
    }

    @Test(arguments: [80, 115, 190, 280, 420] as [Float]) func measuresThePitch(_ hertz: Float) throws {
        let pitch = try #require(Pitch.of(voice(hertz)))
        #expect(abs(pitch / hertz - 1) < 0.03)
    }

    @Test func noiseAndSilenceHaveNoPitch() {
        #expect(Pitch.of([Float](repeating: 0, count: SpeechDetector.chunk)) == nil)
        #expect(Pitch.of((0..<SpeechDetector.chunk).map { _ in Float.random(in: -0.1...0.1) }) == nil)
    }

    private let chunk = [Float](repeating: 0.1, count: SpeechDetector.chunk)
    private var chunks: Int { (ToneCollector.needed + chunk.count - 1) / chunk.count }

    private func talk(_ tones: inout ToneCollector, _ pitch: Float, _ count: Int) {
        for _ in 0..<count { tones.add(chunk, pitch: pitch) }
    }

    @Test func goesThroughTheTonesAndCountsOnlyTheRightOne() {
        var tones = ToneCollector()
        talk(&tones, 120, chunks)
        #expect(tones.tone == .higher)
        // Still the normal tone, then a pause: neither counts.
        talk(&tones, 120, 50)
        tones.add(nil, pitch: nil)
        #expect(tones.recording.progress == 0)
        #expect(tones.recording.offset == nil)
        talk(&tones, 120 * pow(2, 4 / 12), chunks)
        #expect(tones.tone == .high)
        talk(&tones, 120 * pow(2, 9 / 12), chunks)
        #expect(tones.recording == VoiceRecording(tone: .lower, finished: [.normal, .higher, .high]))
        talk(&tones, 120 * pow(2, -3 / 12), chunks)
        #expect(tones.tone == nil)
        #expect(tones.speech.count == 4)
    }

    @Test func aToneCanBeSkippedButNotTheNormalOne() {
        var tones = ToneCollector()
        tones.skip()
        #expect(tones.tone == .normal)
        talk(&tones, 200, chunks)
        talk(&tones, 200 * pow(2, 4 / 12), 5)
        tones.skip()
        tones.skip()
        tones.skip()
        #expect(tones.tone == nil)
        #expect(Array(tones.speech.keys) == [.normal])
    }
}
