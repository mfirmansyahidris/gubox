/// Startup volume capacity and the read/write speed of all block storage.
public struct DiskUsage: Sendable, Equatable {
    public var totalCapacity: UInt64
    public var availableCapacity: UInt64
    public var readPerSecond: Double
    public var writePerSecond: Double

    public init(
        totalCapacity: UInt64,
        availableCapacity: UInt64,
        readPerSecond: Double,
        writePerSecond: Double
    ) {
        self.totalCapacity = totalCapacity
        self.availableCapacity = availableCapacity
        self.readPerSecond = readPerSecond
        self.writePerSecond = writePerSecond
    }

    public var usedCapacity: UInt64 {
        totalCapacity > availableCapacity ? totalCapacity - availableCapacity : 0
    }

    public var usedFraction: Double {
        totalCapacity > 0 ? Double(usedCapacity) / Double(totalCapacity) : 0
    }
}
