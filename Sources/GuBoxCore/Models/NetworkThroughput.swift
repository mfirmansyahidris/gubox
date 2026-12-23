/// Network speed across physical interfaces plus totals since boot.
public struct NetworkThroughput: Sendable, Equatable {
    public var downloadPerSecond: Double
    public var uploadPerSecond: Double
    public var totalDownloaded: UInt64
    public var totalUploaded: UInt64

    public init(
        downloadPerSecond: Double,
        uploadPerSecond: Double,
        totalDownloaded: UInt64,
        totalUploaded: UInt64
    ) {
        self.downloadPerSecond = downloadPerSecond
        self.uploadPerSecond = uploadPerSecond
        self.totalDownloaded = totalDownloaded
        self.totalUploaded = totalUploaded
    }

    public static let zero = NetworkThroughput(
        downloadPerSecond: 0,
        uploadPerSecond: 0,
        totalDownloaded: 0,
        totalUploaded: 0
    )
}

/// Cumulative received and sent byte counters.
public struct ByteCounters: Sendable, Equatable {
    public var received: UInt64
    public var sent: UInt64

    public init(received: UInt64, sent: UInt64) {
        self.received = received
        self.sent = sent
    }
}
