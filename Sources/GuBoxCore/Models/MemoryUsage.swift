/// Physical memory breakdown in bytes, using the same buckets as Activity Monitor.
public struct MemoryUsage: Sendable, Equatable {
    public var total: UInt64
    public var app: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    /// File cache and purgeable memory the system can reclaim at any time.
    public var cached: UInt64
    public var swapUsed: UInt64
    public var swapTotal: UInt64

    public init(
        total: UInt64,
        app: UInt64,
        wired: UInt64,
        compressed: UInt64,
        cached: UInt64,
        swapUsed: UInt64,
        swapTotal: UInt64
    ) {
        self.total = total
        self.app = app
        self.wired = wired
        self.compressed = compressed
        self.cached = cached
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
    }

    public var used: UInt64 { app + wired + compressed }
    public var free: UInt64 { total > used ? total - used : 0 }
    public var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}
