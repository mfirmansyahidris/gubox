import AppKit
import AVFoundation
import GuBoxKit
import ScreenCaptureKit

/// Records one display to a small file, without the time shown beside the notch. Nothing
/// exists while it is off; macOS sends a picture only when something on screen changes.
@MainActor
final class ScreenRecorder: NSObject {
    /// Started, or ended.
    var onChange: (() -> Void)?
    /// It ended, by `stop` or by macOS: the finished file, or nil when it failed.
    var onEnd: ((URL?) -> Void)?
    /// From the moment it was asked to start until the file is finished.
    private(set) var isOn = false
    private var startedAt: Date?
    var elapsed: TimeInterval { startedAt.map { -$0.timeIntervalSinceNow } ?? 0 }

    private var stream: SCStream?
    private var file: VideoFile?
    /// Asked to end, and doing so.
    private var isEnding = false, isFinishing = false
    /// Keeps the display on: without it a recording of something being watched would end.
    private var activity: NSObjectProtocol?

    /// Unfinished recordings, away from the shelf: what is still here when guBOX Notch
    /// starts was cut short.
    nonisolated static var folder: URL {
        ShelfContent.folder.deletingLastPathComponent().appendingPathComponent("Recording", isDirectory: true)
    }

    func start(on screen: NSScreen, quality: RecordQuality) {
        guard !isOn else { return }
        isOn = true
        (isEnding, isFinishing) = (false, false)
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled],
                                                         reason: "guBOX Notch: Screen recording")
        onChange?()
        let display = screen.displayID, size = screen.frame.size, scale = screen.backingScaleFactor
        Task {
            do {
                try await begin(display: display, size: size, scale: scale, quality: quality)
                if isEnding { await finish() } else { startedAt = Date(); onChange?() }
            } catch {
                await finish()
            }
        }
    }

    private func begin(display: CGDirectDisplayID, size: CGSize, scale: CGFloat, quality: RecordQuality) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let shown = content.displays.first(where: { $0.displayID == display }) else { throw CocoaError(.featureUnsupported) }
        // Only the time beside the notch stays out; what Present draws belongs in the recording.
        let pill = content.windows.filter {
            $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
                && $0.windowLayer == NSWindow.Level.statusBar.rawValue
        }
        let setup = SCStreamConfiguration()
        // Video needs even sizes.
        setup.width = Int(size.width * scale) / 2 * 2
        setup.height = Int(size.height * scale) / 2 * 2
        setup.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        // The encoder's own format: less than half the memory of plain colours.
        setup.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        setup.colorSpaceName = CGColorSpace.itur_709
        setup.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        setup.queueDepth = 5
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let file = try VideoFile(url: Self.folder.appendingPathComponent(Self.name(at: Date())),
                                 width: setup.width, height: setup.height, quality: quality)
        self.file = file
        let stream = SCStream(filter: SCContentFilter(display: shown, excludingWindows: pill), configuration: setup, delegate: self)
        try stream.addStreamOutput(file, type: .screen, sampleHandlerQueue: file.queue)
        try await stream.startCapture()
        self.stream = stream
    }

    /// Ends the recording; `onEnd` gets the file a moment later.
    func stop() {
        guard isOn, !isEnding else { return }
        isEnding = true
        // Still starting: `start` finishes it.
        if stream != nil { Task { await finish() } }
    }

    private func finish() async {
        guard !isFinishing else { return }
        (isEnding, isFinishing) = (true, true)
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        if let stream { try? await stream.stopCapture() }
        stream = nil
        var finished: URL?
        if let file, await file.finish(at: end) { finished = Self.moveToShelf(file.url) }
        file = nil
        startedAt = nil
        isOn = false
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        onChange?()
        onEnd?(finished)
    }

    // MARK: Files

    static func name(at date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screen recording \(format.string(from: date)).mp4"
    }

    /// Into the shelf's own folder: on the same disk, so it takes no time.
    private nonisolated static func moveToShelf(_ file: URL) -> URL {
        let target = ShelfContent.folder.appendingPathComponent(file.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: ShelfContent.folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: file, to: target)
            return target
        } catch {
            return file
        }
    }

    /// Recordings that guBOX Notch could not finish, such as when the Mac lost power. They
    /// play up to a few seconds before that; one that ended sooner doesn't, and goes to the Trash.
    nonisolated static func cutShort() async -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var kept: [URL] = []
        for file in files where file.pathExtension == "mp4" {
            if (try? await AVURLAsset(url: file).load(.isPlayable)) == true {
                kept.append(moveToShelf(file))
            } else {
                try? FileManager.default.trashItem(at: file, resultingItemURL: nil)
            }
        }
        return kept
    }
}

extension ScreenRecorder: SCStreamDelegate {
    /// macOS ended it: its own Stop button, or the display is gone. What there is, is kept.
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard self.stream != nil else { return }
                self.stream = nil
                if !self.isEnding { Task { await self.finish() } }
            }
        }
    }
}

/// The Screen Recording permission, for recording and for Present's zoom.
@MainActor
enum ScreenAccess {
    private static let askedKey = "island.present.zoomAsked"

    /// macOS answers once and keeps to it until guBOX Notch is opened again.
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }
    /// It may be allowed by now, which counts after opening again.
    static var wasAsked: Bool { UserDefaults.standard.bool(forKey: askedKey) }

    /// The first time macOS asks by itself; after that only its settings can allow it.
    static func ask() {
        if wasAsked {
            IslandUI.openPrivacySettings("Privacy_ScreenCapture")
        } else {
            UserDefaults.standard.set(true, forKey: askedKey)
            CGRequestScreenCaptureAccess()
        }
    }
}
