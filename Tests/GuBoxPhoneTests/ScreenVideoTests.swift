import Foundation
import Testing
import VideoToolbox
@testable import GuBoxPhone

struct ScreenVideoTests {
    @Test func findsTheParts() {
        #expect(ScreenVideo.units(Data([0, 0, 0, 1, 0x67, 1, 0, 0, 1, 0x68, 2, 0, 0, 3, 0, 0, 0, 1, 0x65, 9])) == [Data([0x67, 1]), Data([0x68, 2, 0, 0, 3]), Data([0x65, 9])])
        #expect(ScreenVideo.units(Data([1, 2, 3])).isEmpty)
        #expect(ScreenVideo.units(Data()).isEmpty)
    }

    @Test func nonsenseShowsNothing() {
        let video = ScreenVideo { _ in Issue.record("A picture from nothing") }
        video.take(picture: Data([0, 0, 1, 0x65, 1, 2]))
        video.take(setup: Data([0, 0, 1, 0x67, 1, 0, 0, 1, 0x68, 2]))
        video.take(picture: Data([0, 0, 1, 0x65, 1, 2]))
        video.finish()
    }

    @Test func showsWhatAnEncoderMade() throws {
        final class Shown: @unchecked Sendable { var sizes: [Int] = [], png: Data?; let lock = NSLock() }
        let shown = Shown()
        let video = ScreenVideo { image in
            shown.lock.withLock {
                shown.sizes.append(CVPixelBufferGetWidth(image))
                shown.png = ScreenVideo.png(image)
            }
        }
        for (width, height) in [(320, 640), (640, 320)] {
            let (setup, pictures) = try encoded(width, height, count: 3)
            video.take(setup: setup)
            pictures.forEach(video.take(picture:))
            video.finish()
        }
        #expect(shown.sizes == [320, 320, 320, 640, 640, 640])
        #expect(shown.png?.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
    }

    /// As a phone sends it: with 0 0 0 1 in front of each part.
    private func encoded(_ width: Int, _ height: Int, count: Int) throws -> (Data, [Data]) {
        var session: VTCompressionSession?
        VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
                                   imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        let encoder = try #require(session)
        VTSessionSetProperty(encoder, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        var samples: [CMSampleBuffer] = []
        for number in 0..<count {
            var image: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &image)
            let picture = try #require(image)
            CVPixelBufferLockBaseAddress(picture, [])
            memset(CVPixelBufferGetBaseAddress(picture), Int32(number * 60), CVPixelBufferGetDataSize(picture))
            CVPixelBufferUnlockBaseAddress(picture, [])
            VTCompressionSessionEncodeFrame(encoder, imageBuffer: picture, presentationTimeStamp: CMTime(value: CMTimeValue(number), timescale: 30), duration: .invalid,
                                            frameProperties: nil, infoFlagsOut: nil) { _, _, sample in sample.map { samples.append($0) } }
        }
        VTCompressionSessionCompleteFrames(encoder, untilPresentationTimeStamp: .invalid)
        let start = Data([0, 0, 0, 1]), format = try #require(samples.first.flatMap(CMSampleBufferGetFormatDescription))
        var setup = Data()
        for index in 0..<2 {
            var bytes: UnsafePointer<UInt8>?, size = 0
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: index, parameterSetPointerOut: &bytes, parameterSetSizeOut: &size, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
            setup += start + Data(bytes: try #require(bytes), count: size)
        }
        return (setup, try samples.map { sample in
            var all = try #require(CMSampleBufferGetDataBuffer(sample)).dataBytes(), out = Data()
            while all.count > 4 {
                let size = Int(all.big(at: 0) as UInt32)
                out += start + all.dropFirst(4).prefix(size)
                all = Data(all.dropFirst(4 + size))
            }
            return out
        })
    }
}
