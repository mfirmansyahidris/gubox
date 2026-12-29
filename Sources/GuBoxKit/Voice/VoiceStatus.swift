import Foundation

/// What the dashboard asks the Voice helper to do, sent with `GuBoxMessage.voiceCommand`.
public enum VoiceCommand: String, Sendable {
    /// Shows macOS's own question about the microphone.
    case requestMicrophone
    /// Listens to the user's voice, to know it later.
    case record
    /// Goes on to the next tone without this one.
    case skipTone
    case cancelRecording
    /// Deletes the saved voice.
    case forgetVoice
    /// Shows live what passes through, without an app that uses guBOX Mic, and records it.
    case test
    /// Ends the test and plays back what other apps would have heard.
    case stopTest
    case playTest
    case stopPlaying
    /// Ends the test or its playback, and drops what was recorded.
    case forgetTest
    /// The Voice page is open. Sent again every few seconds; without it the helper sends no
    /// levels, and stops a test or a recording.
    case watch

    public func send() { GuBoxMessage.voiceCommand.post(section: rawValue, to: GuBoxProcess.voiceID) }
}

/// What the Voice helper last reported, kept in the shared settings.
public struct VoiceStatus: Codable, Equatable, Sendable {
    public enum Microphone: String, Codable, Sendable { case notAsked, denied, allowed }
    public enum Problem: String, Codable, Sendable { case noMicrophone, models }

    public var microphone = Microphone.notAsked
    /// The user's voice is known.
    public var hasVoice = false
    /// How many tones the voice was recorded in.
    public var tones = 0
    /// An app uses guBOX Mic.
    public var isInUse = false
    public var isTesting = false
    /// A test can be played back.
    public var hasTest = false
    public var isPlaying = false
    public var isRecording = false
    public var problem: Problem?

    public init() {}

    static let key = "voice.status"

    public static func load(from defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> VoiceStatus {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(VoiceStatus.self, from: $0) } ?? VoiceStatus()
    }

    /// Called from the helper.
    public func report(to defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
        GuBoxMessage.voiceStatusChanged.post()
    }
}
