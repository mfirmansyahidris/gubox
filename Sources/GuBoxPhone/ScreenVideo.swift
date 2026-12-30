import CoreImage
import VideoToolbox

/// What comes from a phone that shares its screen. ScreenFeed.java is its other half.
public enum LinkScreen: Equatable, Sendable {
    /// With the phone's name.
    case began(String)
    /// The video's size and kind, before the first picture and each time the phone is turned.
    case setup(Data)
    case picture(Data)
    /// The phone is there, and nothing on its screen moves.
    case nothing
    case ended

    /// Nil for a kind that a newer app may send.
    init?(piece: Data) {
        switch piece.first {
        case 0: self = .nothing
        case 1: self = .setup(Data(piece.dropFirst()))
        case 2, 3: self = .picture(Data(piece.dropFirst()))
        default: return nil
        }
    }
}

/// Turns the phone's H.264 video into pictures, with the Mac's video hardware.
/// Used on one queue; `show` is called on another thread.
final class ScreenVideo: @unchecked Sendable {
    private let show: @Sendable (CVPixelBuffer) -> Void
    private var format: CMVideoFormatDescription?
    private var session: VTDecompressionSession?

    init(show: @escaping @Sendable (CVPixelBuffer) -> Void) { self.show = show }

    deinit { close() }

    func take(setup: Data) {
        let units = Self.units(setup)
        guard let sps = units.first(where: { $0.first.map { $0 & 31 } == 7 }), let pps = units.first(where: { $0.first.map { $0 & 31 } == 8 }) else { return }
        var new: CMVideoFormatDescription?
        sps.withUnsafeBytes { sps in
            pps.withUnsafeBytes { pps in
                let sets = [sps.bindMemory(to: UInt8.self).baseAddress!, pps.bindMemory(to: UInt8.self).baseAddress!]
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: 2, parameterSetPointers: sets,
                                                                       parameterSetSizes: [sps.count, pps.count], nalUnitHeaderLength: 4, formatDescriptionOut: &new)
            }
        }
        guard let new else { return }
        format = new
        open()
    }

    func take(picture: Data) {
        guard let format, let session, let sample = Self.sample(Self.units(picture), format) else { return }
        // After the Mac slept its session may be gone. The next key picture starts anew.
        if VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [._EnableAsynchronousDecompression], frameRefcon: nil, infoFlagsOut: nil) == kVTInvalidSessionErr { open() }
    }

    /// Waits until what was given is shown.
    func finish() { session.map { _ = VTDecompressionSessionWaitForAsynchronousFrames($0) } }

    func close() {
        finish()
        session.map(VTDecompressionSessionInvalidate)
        session = nil
    }

    private func open() {
        close()
        guard let format else { return }
        var callback = VTDecompressionOutputCallbackRecord(decompressionOutputCallback: { owner, _, _, _, image, _, _ in
            guard let owner, let image else { return }
            Unmanaged<ScreenVideo>.fromOpaque(owner).takeUnretainedValue().show(image)
        }, decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque())
        let picture = [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] as CFDictionary
        VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: picture, outputCallback: &callback, decompressionSessionOut: &session)
        session.map { _ = VTSessionSetProperty($0, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue) }
    }

    /// The parts of a piece of video, which start with 0 0 1.
    static func units(_ data: Data) -> [Data] {
        var found: [Data] = []
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var start: Int?, at = 0
            func end(_ place: Int) {
                guard let start else { return }
                // Zeros before the next start belong to it.
                var last = place
                while last > start, bytes[last - 1] == 0 { last -= 1 }
                if last > start { found.append(Data(bytes[start..<last])) }
            }
            while at + 2 < bytes.count {
                if bytes[at + 2] > 1 {
                    at += 3
                } else if bytes[at] == 0, bytes[at + 1] == 0, bytes[at + 2] == 1 {
                    end(at)
                    start = at + 3
                    at += 3
                } else {
                    at += 1
                }
            }
            end(bytes.count)
        }
        return found
    }

    /// As VideoToolbox wants them: with their size in front.
    private static func sample(_ units: [Data], _ format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var bytes = Data()
        for unit in units where ![7, 8, 9].contains(unit[0] & 31) {
            bytes.add(big: UInt32(unit.count))
            bytes.append(unit)
        }
        var block: CMBlockBuffer?, sample: CMSampleBuffer?, size = bytes.count
        guard size > 0, CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil,
                                                          offsetToData: 0, dataLength: size, flags: 0, blockBufferOut: &block) == noErr, let block,
              bytes.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: size) }) == noErr
        else { return nil }
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil,
                                  sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        return sample
    }

    static func png(_ picture: CVPixelBuffer) -> Data? {
        CIContext().pngRepresentation(of: CIImage(cvPixelBuffer: picture), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}
