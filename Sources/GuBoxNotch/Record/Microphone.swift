import AVFoundation

/// The microphone chosen in the Mac's Sound settings. It is on only while recording.
final class Microphone: NSObject, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let hear: (CMSampleBuffer, CMTime) -> Void

    static var isAllowed: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }

    /// `hear` gets each piece on `queue`, with the time it was heard on the Mac's own clock.
    init(on queue: DispatchQueue, hear: @escaping (CMSampleBuffer, CMTime) -> Void) throws {
        self.hear = hear
        super.init()
        guard let device = AVCaptureDevice.default(for: .audio) else { throw CocoaError(.featureUnsupported) }
        let input = try AVCaptureDeviceInput(device: device), output = AVCaptureAudioDataOutput()
        guard session.canAddInput(input), session.canAddOutput(output) else { throw CocoaError(.featureUnsupported) }
        output.setSampleBufferDelegate(self, queue: queue)
        session.addInput(input)
        session.addOutput(output)
    }

    /// Both wait for the microphone, so not on the main thread.
    nonisolated func start() async { session.startRunning() }
    nonisolated func stop() async { session.stopRunning() }
}

extension Microphone: AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = sampleBuffer.presentationTimeStamp, own = CMClockGetHostTimeClock()
        hear(sampleBuffer, session.synchronizationClock.map { CMSyncConvertTime(time, from: $0, to: own) } ?? time)
    }
}
