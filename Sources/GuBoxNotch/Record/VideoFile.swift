import AVFoundation
import GuBoxKit
import ScreenCaptureKit

/// How small a recording gets.
enum RecordQuality: String, CaseIterable {
    case small, high

    /// The encoder's own scale. Much below a half, text smears while the screen scrolls.
    var level: Double { self == .small ? 0.5 : 0.75 }

    var title: String { self == .small ? L10n.Recorder.small : L10n.Recorder.high }
    var symbol: String { self == .small ? "doc.zipper" : "sparkles" }
}

/// The file of a screen recording: HEVC, written by the Mac's video hardware while
/// recording. Everything here runs on `queue`.
final class VideoFile: NSObject, @unchecked Sendable {
    let url: URL
    let queue = DispatchQueue(label: "recording", qos: .userInitiated)
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    /// The newest picture, until the encoder has room for it. One that waits is replaced
    /// by the next, but the last one is never lost: the screen may stay like that.
    private var waiting: CMSampleBuffer?
    private var last = CMTime.invalid

    private let sound: RecordSound
    private var soundInput: AVAssetWriterInput?
    /// From the first picture on.
    private var mixer: SoundMixer?
    private var soundWaiting: [CMSampleBuffer] = []

    init(url: URL, width: Int, height: Int, quality: RecordQuality, sound: RecordSound = RecordSound()) throws {
        self.url = url
        self.sound = sound
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // Cut short, by a crash or a power cut, it still plays up to here.
        writer.movieFragmentInterval = CMTime(value: 5, timescale: 1)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoQualityKey: quality.level,
                AVVideoExpectedSourceFrameRateKey: 30,
                AVVideoMaxKeyFrameIntervalDurationKey: 10
            ] as [String: Any]
        ])
        input.expectsMediaDataInRealTime = true
        super.init()
        writer.add(input)
        if sound.isOn {
            let soundInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: SoundMixer.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000
            ])
            soundInput.expectsMediaDataInRealTime = true
            writer.add(soundInput)
            self.soundInput = soundInput
        }
    }

    func append(_ picture: CMSampleBuffer) {
        waiting = picture
        flush()
    }

    private func flush() {
        guard let picture = waiting else { return }
        let time = picture.presentationTimeStamp
        if writer.status == .unknown {
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: time)
            mixer = SoundMixer(from: time, for: sound)
        }
        guard writer.status == .writing else { return }
        guard input.isReadyForMoreMediaData else {
            queue.asyncAfter(deadline: .now() + 0.02) { [weak self] in self?.flush() }
            return
        }
        waiting = nil
        guard !last.isValid || time > last else { return }
        if input.append(picture) { last = time }
    }

    /// A piece of sound, heard at `time`. What comes before the first picture is left out.
    func hear(_ piece: CMSampleBuffer, at time: CMTime, from source: SoundMixer.Source) {
        guard let mixer else { return }
        mixer.add(piece, at: time, from: source)
        if let mixed = mixer.take() { soundWaiting.append(mixed) }
        flushSound()
    }

    private func flushSound() {
        while let next = soundWaiting.first, let soundInput, soundInput.isReadyForMoreMediaData, writer.status == .writing {
            soundInput.append(next)
            soundWaiting.removeFirst()
        }
    }

    /// Ends the file at `end`, as nothing arrives while the screen stays the same. False
    /// when there is nothing to keep.
    func finish(at end: CMTime) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                flush()
                waiting = nil
                guard writer.status == .writing, last.isValid else {
                    if writer.status == .writing { writer.cancelWriting() }
                    done.resume(returning: false)
                    return
                }
                if let rest = mixer?.take(until: end) { soundWaiting.append(rest) }
                flushSound()
                input.markAsFinished()
                soundInput?.markAsFinished()
                writer.endSession(atSourceTime: max(end, last + CMTime(value: 1, timescale: 30)))
                writer.finishWriting { [self] in done.resume(returning: writer.status == .completed) }
            }
        }
    }
}

extension VideoFile: SCStreamOutput {
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio {
            hear(sampleBuffer, at: sampleBuffer.presentationTimeStamp, from: .mac)
        } else if sampleBuffer.imageBuffer != nil {
            // No picture when nothing changed.
            append(sampleBuffer)
        }
    }
}
