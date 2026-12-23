/// What a full ring means for a rate (bytes per second): never below `floor`, raised by
/// the fastest speed seen, and never above `cap` (the link speed, when known).
public struct RateScale: Equatable, Sendable {
    public let floor: Double
    /// Seconds a peak is remembered; nil keeps it until `reset()`.
    public let memory: Int?
    public var cap: Double?
    private var peaks: [Double] = []
    private var peak: Double = 0

    public init(floor: Double, memory: Int?) {
        self.floor = floor
        self.memory = memory
    }

    public var reference: Double {
        let raised = max(floor, peak)
        guard let cap else { return raised }
        return min(raised, max(cap, floor))
    }

    public mutating func add(_ value: Double) {
        guard let memory else {
            peak = max(peak, value)
            return
        }
        peaks.append(value)
        if peaks.count > memory { peaks.removeFirst(peaks.count - memory) }
        peak = peaks.max() ?? 0
    }

    public mutating func reset() {
        peaks.removeAll(keepingCapacity: true)
        peak = 0
    }
}
