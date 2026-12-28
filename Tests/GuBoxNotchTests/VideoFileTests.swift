import AVFoundation
import Testing
@testable import GuBoxNotch

@Suite("Recording file")
struct VideoFileTests {
    private static let size = (width: 640, height: 400)

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("recording-\(UUID().uuidString).mp4")
    }

    /// A grey picture, darker or lighter by `shade`, as the screen would send it at `time`.
    private func picture(_ shade: UInt8, at time: Double, size: (width: Int, height: Int) = size) throws -> CMSampleBuffer {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary
        CVPixelBufferCreate(nil, size.width, size.height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &buffer)
        let pixels = try #require(buffer)
        CVPixelBufferLockBaseAddress(pixels, [])
        for (plane, value) in [(0, shade), (1, UInt8(128))] {
            memset(CVPixelBufferGetBaseAddressOfPlane(pixels, plane), Int32(value),
                   CVPixelBufferGetBytesPerRowOfPlane(pixels, plane) * CVPixelBufferGetHeightOfPlane(pixels, plane))
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        let format = try CMVideoFormatDescription(imageBuffer: pixels)
        return try CMSampleBuffer(imageBuffer: pixels, formatDescription: format, sampleTiming: CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 600), decodeTimeStamp: .invalid))
    }

    /// The brightness, 0 to 1, of the middle of the picture shown at `time`.
    private func brightness(of asset: AVAsset, at time: Double) async throws -> Double {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Double(pixel[0]) / 255
    }

    @Test(arguments: RecordQuality.allCases)
    func lastsAsLongAsTheRecording(_ quality: RecordQuality) async throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try VideoFile(url: url, width: Self.size.width, height: Self.size.height, quality: quality)
        // Two pictures, and then a screen that stays the same until 12 s.
        for (shade, time) in [(UInt8(40), 100.0), (UInt8(200), 101)] {
            let picture = try picture(shade, at: time)
            file.queue.sync { file.append(picture) }
        }
        #expect(await file.finish(at: CMTime(value: 112, timescale: 1)))

        let asset = AVURLAsset(url: url)
        #expect(abs(try await asset.load(.duration).seconds - 12) < 0.05)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: Self.size.width, height: Self.size.height))
        #expect(try await track.load(.formatDescriptions).first?.mediaSubType == .hevc)
        #expect(try await brightness(of: asset, at: 0.5) < 0.3)
        #expect(try await brightness(of: asset, at: 11) > 0.6)
    }

    /// The screen stays the same for 20 s while the Mac plays a sound: all of it is there.
    @Test func soundGoesOnWhileTheScreenStaysTheSame() async throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try VideoFile(url: url, width: Self.size.width, height: Self.size.height, quality: .small, sound: RecordSound(mac: true, microphone: true))
        let picture = try picture(200, at: 100)
        file.queue.sync { file.append(picture) }
        // Quiet, but loud from 15 s on.
        for index in 0..<200 {
            let level: Float = index >= 150 ? 0.4 : 0.01
            // Never still, or there is nothing to hear.
            let mac = try soundPiece([level, level], count: 4800), voice = try soundPiece([level], count: 4800)
            let time = CMTime(value: CMTimeValue(1000 + index), timescale: 10)
            file.queue.sync {
                file.hear(mac, at: time, from: .mac)
                file.hear(voice, at: time, from: .microphone)
            }
            // Faster than real, but not all at once.
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await file.finish(at: CMTime(value: 120, timescale: 1)))

        let asset = AVURLAsset(url: url)
        #expect(abs(try await asset.load(.duration).seconds - 20) < 0.1)
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
        #expect(try await brightness(of: asset, at: 19) > 0.6)
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        #expect(abs(try await track.load(.timeRange).duration.seconds - 20) < 0.1)
        let audio = try AVAudioFile(forReading: url)
        #expect(audio.fileFormat.channelCount == 2 && abs(Double(audio.length) / 48_000 - 20) < 0.1)
        #expect(try peak(of: audio, at: 5) < 0.1)
        #expect(try peak(of: audio, at: 15) > 0.3)
    }

    /// The loudest sample in the half second round `time`.
    private func peak(of audio: AVAudioFile, at time: Double) throws -> Float {
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 24_000))
        audio.framePosition = AVAudioFramePosition((time - 0.25) * 48_000)
        try audio.read(into: buffer, frameCount: 24_000)
        return (0..<Int(buffer.frameLength)).map { abs(buffer.floatChannelData![0][$0]) }.max() ?? 0
    }

    /// The smallest and the narrowest area that can be picked, on a screen with 1 pixel a point.
    @Test(arguments: [(64, 64), (64, 1400), (3000, 64)])
    func smallAreasCanBeRecorded(_ size: (width: Int, height: Int)) async throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try VideoFile(url: url, width: size.width, height: size.height, quality: .small)
        for time in [1.0, 2] {
            let picture = try picture(200, at: time, size: size)
            file.queue.sync { file.append(picture) }
        }
        #expect(await file.finish(at: CMTime(value: 3, timescale: 1)))
        #expect(try await brightness(of: AVURLAsset(url: url), at: 1.5) > 0.6)
    }

    @Test func nothingRecordedIsNoFile() async throws {
        let url = temporaryFile()
        let file = try VideoFile(url: url, width: Self.size.width, height: Self.size.height, quality: .small)
        #expect(await !file.finish(at: CMTime(value: 1, timescale: 1)))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    /// As many pictures at once as the encoder won't take: the newest is still there at the end.
    @Test func keepsTheLastPicture() async throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try VideoFile(url: url, width: Self.size.width, height: Self.size.height, quality: .small)
        for index in 0..<300 {
            let picture = try picture(index == 299 ? 220 : 40, at: 1 + Double(index) / 30)
            file.queue.sync { file.append(picture) }
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(await file.finish(at: CMTime(value: 13, timescale: 1)))
        #expect(try await brightness(of: AVURLAsset(url: url), at: 11.5) > 0.6)
    }
}
