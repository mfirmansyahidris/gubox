import LookoutCore

/// Values the menu bar item draws, copied out of the monitor so drawing never touches live state.
/// Equatable, so the item is redrawn only when something visible changed.
public struct StatusSnapshot: Equatable, Sendable {
    /// Bars in the CPU history bars.
    public static let historyBars = 8
    /// Samples in a menu bar line graph.
    public static let graphSamples = 20

    public var cpuTotal: Double = 0
    public var cpuUser: Double = 0
    public var cpuSystem: Double = 0
    public var cpuHistory: [Double] = []
    public var memoryUsed: Double = 0
    public var memoryApp: Double = 0
    public var memoryWired: Double = 0
    public var memoryCompressed: Double = 0
    public var memoryHistory: [Double] = []
    public var download: Double = 0
    public var upload: Double = 0
    public var downloadHistory: [Double] = []
    public var uploadHistory: [Double] = []
    public var diskUsed: Double = 0

    /// - Parameter graphs: copy histories for line graphs. Off when no graph is shown,
    ///   so the item is redrawn only when its displayed values change.
    @MainActor
    public init(monitor: SystemMonitor, graphs: Bool) {
        cpuTotal = monitor.cpu.total
        cpuUser = monitor.cpu.user
        cpuSystem = monitor.cpu.system
        cpuHistory = Array(monitor.cpuHistory.values.suffix(graphs ? Self.graphSamples : Self.historyBars))

        if let memory = monitor.memory, memory.total > 0 {
            let total = Double(memory.total)
            memoryUsed = memory.usedFraction
            memoryApp = Double(memory.app) / total
            memoryWired = Double(memory.wired) / total
            memoryCompressed = Double(memory.compressed) / total
        }

        download = monitor.network.downloadPerSecond
        upload = monitor.network.uploadPerSecond
        diskUsed = monitor.disk?.usedFraction ?? 0

        if graphs {
            memoryHistory = Array(monitor.memoryHistory.values.suffix(Self.graphSamples))
            downloadHistory = Array(monitor.downloadHistory.values.suffix(Self.graphSamples))
            uploadHistory = Array(monitor.uploadHistory.values.suffix(Self.graphSamples))
        }
    }

    /// Share used for ring, bars, pie and thresholds. Network has none.
    public func fraction(for metric: StatusMetric) -> Double {
        switch metric {
        case .cpu: cpuTotal
        case .memory: memoryUsed
        case .disk: diskUsed
        case .network: 0
        }
    }

    /// Whether the metric is above its threshold (download speed for network).
    public func exceedsThreshold(_ config: StatusItemConfig, for metric: StatusMetric) -> Bool {
        guard config.thresholdEnabled else { return false }
        return metric.usesRateThreshold ? download >= config.threshold : fraction(for: metric) >= config.threshold
    }
}
