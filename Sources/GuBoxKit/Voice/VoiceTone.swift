import Foundation

/// The tones a voice is recorded in. A voice that goes far up or down sounds like someone
/// else's to the model, so it learns the user in each of them.
public enum VoiceTone: Int, Codable, CaseIterable, Sendable {
    case normal, higher, high, lower

    /// Semitones from the user's own normal voice. They overlap a little, as nobody speaks in
    /// one tone. Not far down: many voices sound alike there.
    public var range: ClosedRange<Double> {
        switch self {
        case .normal: -3...3
        case .higher: 1.5...6.5
        case .high: 5.5...16
        case .lower: -6 ... -1
        }
    }
}

/// How far the recording is.
public struct VoiceRecording: Codable, Equatable, Sendable {
    public var tone: VoiceTone
    /// Of this tone, from 0 to 1.
    public var progress: Double
    /// Semitones from the normal voice; nil in a pause.
    public var offset: Double?
    /// The tones that are done; a skipped one is not among them.
    public var finished: [VoiceTone]

    public init(tone: VoiceTone = .normal, progress: Double = 0, offset: Double? = nil, finished: [VoiceTone] = []) {
        self.tone = tone
        self.progress = progress
        self.offset = offset
        self.finished = finished
    }
}
