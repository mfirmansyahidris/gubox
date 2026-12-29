import Foundation

/// What the Voice helper shows on the Voice page while that is open.
public enum VoiceLive: Codable, Equatable, Sendable {
    case sound(VoiceFrame)
    case recording(VoiceRecording)
}

/// A quarter of a second of sound: its spectrum, and how it compares with the user's voice.
public struct VoiceFrame: Codable, Equatable, Sendable {
    /// Tones from low to high in one column of the spectrum.
    public static let bands = 40
    /// Columns in one frame.
    public static let columns = 8
    /// Numbers shown of a voice.
    public static let features = 64

    /// Loudness from 0 to 255: column after column, each from low to high.
    public var spectrum: Data
    public var isSpeech: Bool
    public var passed: Bool
    /// Nil in a pause, and when everyone is let through.
    public var likeness: Double?
    /// From -127 to 127. Empty when there is nothing to compare.
    public var saved: [Int8]
    public var heard: [Int8]

    public init(spectrum: Data, isSpeech: Bool, passed: Bool, likeness: Double? = nil, saved: [Int8] = [], heard: [Int8] = []) {
        self.spectrum = spectrum
        self.isSpeech = isSpeech
        self.passed = passed
        self.likeness = likeness
        self.saved = saved
        self.heard = heard
    }
}

/// Carries `VoiceLive` from the helper to the dashboard, in memory. The distributed
/// notifications guBOX uses elsewhere can be read by every app, and this says a lot about what
/// is said, and by whom.
public enum VoiceLivePort {
    static let name = "\(GuBoxProcess.dashboardID).voice-live"

    @MainActor
    public final class Sender {
        private let name: String
        private var port: CFMessagePort?

        public init() { name = VoiceLivePort.name }
        init(name: String) { self.name = name }

        /// Does nothing when no page listens.
        public func send(_ live: VoiceLive) {
            if port.map(CFMessagePortIsValid) != true { port = CFMessagePortCreateRemote(nil, name as CFString) }
            guard let port, let data = try? JSONEncoder().encode(live) else { return }
            CFMessagePortSendRequest(port, 0, data as CFData, 0.05, 0, nil, nil)
        }
    }

    @MainActor
    public final class Receiver {
        private final class Handler {
            let receive: @MainActor (VoiceLive) -> Void
            init(_ receive: @escaping @MainActor (VoiceLive) -> Void) { self.receive = receive }
        }

        private let handler: Handler
        private let port: CFMessagePort?

        public convenience init(_ receive: @escaping @MainActor (VoiceLive) -> Void) {
            self.init(name: VoiceLivePort.name, receive)
        }

        init(name: String, _ receive: @escaping @MainActor (VoiceLive) -> Void) {
            handler = Handler(receive)
            var context = CFMessagePortContext(
                version: 0, info: Unmanaged.passUnretained(handler).toOpaque(), retain: nil, release: nil, copyDescription: nil
            )
            port = CFMessagePortCreateLocal(nil, name as CFString, { _, _, data, info in
                guard let data, let info, let live = try? JSONDecoder().decode(VoiceLive.self, from: data as Data) else { return nil }
                let handler = Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue()
                // Its source is on the main run loop.
                nonisolated(unsafe) let receiver = handler
                MainActor.assumeIsolated { receiver.receive(live) }
                return nil
            }, &context, nil)
            guard let port else { return }
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, port, 0), .commonModes)
        }

        /// Call it when done; nothing arrives afterwards.
        public func stop() { port.map(CFMessagePortInvalidate) }
    }
}
