/// Whether a voice is alike enough, one moment after the other. The helper decides with it, and
/// the page shows with it how a test would have gone with another limit.
public struct VoiceMatch: Sendable {
    /// Once open, a slightly weaker match keeps it open.
    static let slack: Float = 0.05

    public var limit: Float
    private var isOpen = false

    public init(limit: Float) { self.limit = limit }

    /// `likeness` is nil in a pause.
    public mutating func passes(_ likeness: Float?) -> Bool {
        isOpen = likeness.map { $0 >= (isOpen ? limit - Self.slack : limit) } ?? false
        return isOpen
    }
}
