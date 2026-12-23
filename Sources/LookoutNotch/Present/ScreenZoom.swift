import AppKit
import ScreenCaptureKit

/// A live picture of one display without Lookout Notch's own windows, for the zoom. Runs
/// only while zoomed in; macOS sends a picture only when something on screen changes.
@MainActor
final class ScreenZoom: NSObject {
    var onPicture: ((IOSurface) -> Void)?
    /// It could not start, or macOS stopped it.
    var onStop: (() -> Void)?

    private var stream: SCStream?
    private var isWanted = false

    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    func start(display: CGDirectDisplayID, size: CGSize, scale: CGFloat) {
        guard !isWanted else { return }
        isWanted = true
        Task { [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let self, self.isWanted else { return }
                guard let shown = content.displays.first(where: { $0.displayID == display }) else { return self.failed() }
                let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                let filter = SCContentFilter(display: shown, excludingApplications: own, exceptingWindows: [])
                let setup = SCStreamConfiguration()
                setup.width = Int(size.width * scale)
                setup.height = Int(size.height * scale)
                setup.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                setup.pixelFormat = kCVPixelFormatType_32BGRA
                // The real pointer shows on top.
                setup.showsCursor = false
                let stream = SCStream(filter: filter, configuration: setup, delegate: self)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
                self.stream = stream
                try await stream.startCapture()
                if !self.isWanted { try? await stream.stopCapture() }
            } catch {
                self?.failed()
            }
        }
    }

    func stop() {
        isWanted = false
        guard let stream else { return }
        self.stream = nil
        Task { try? await stream.stopCapture() }
    }

    private func failed() {
        guard isWanted else { return }
        isWanted = false
        stream = nil
        onStop?()
    }
}

extension ScreenZoom: SCStreamOutput, SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // No picture when nothing changed.
        guard let buffer = sampleBuffer.imageBuffer, let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return }
        let picture = unsafeBitCast(surface, to: IOSurface.self)
        MainActor.assumeIsolated {
            if isWanted { onPicture?(picture) }
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.failed() } }
    }
}
