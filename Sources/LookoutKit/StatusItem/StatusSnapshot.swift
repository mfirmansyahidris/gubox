import LookoutCore

/// The values one menu bar item draws, copied out of the monitor so drawing never
/// touches live state. Equatable, so an item is redrawn only when its own values change.
public struct StatusValues: Equatable, Sendable {
    /// Bars in the CPU history bars.
    public static let historyBars = 8
    /// Samples in a menu bar line graph.
    public static let graphSamples = 20

    /// A share of 0...1, bytes per second (download or read), or °C. Nil when not yet known.
    public var primary: Double?
    /// Upload or write speed for rate metrics; swap in use, in bytes, for memory.
    public var secondary: Double?
    /// Speed of a full ring for rate metrics, in bytes per second.
    public var scale: Double = 1
    /// Pie wedges as shares of 0...1, in palette order.
    public var parts: [Double] = []
    public var history: [Double] = []
    public var secondaryHistory: [Double] = []

    public init() {}

    /// - Parameter graph: copy histories. Off unless a graph or bars are drawn, so the
    ///   item is redrawn only when its displayed value changes.
    @MainActor
    public init(metric: StatusMetric, monitor: SystemMonitor, graph: Bool) {
        let samples = graph ? Self.graphSamples : 0
        func recent(_ values: [Double]) -> [Double] { samples > 0 ? Array(values.suffix(samples)) : [] }

        switch metric {
        case .cpu:
            primary = monitor.cpu.total
            parts = [monitor.cpu.user, monitor.cpu.system]
            history = recent(monitor.cpuHistory.values)
        case .memory:
            if let memory = monitor.memory, memory.total > 0 {
                let total = Double(memory.total)
                primary = memory.usedFraction
                parts = [Double(memory.app) / total, Double(memory.wired) / total, Double(memory.compressed) / total]
                secondary = Double(memory.swapUsed)
            }
            history = recent(monitor.memoryHistory.values)
            secondaryHistory = recent(monitor.swapHistory.values)
        case .network:
            primary = monitor.network.downloadPerSecond
            secondary = monitor.network.uploadPerSecond
            history = recent(monitor.downloadHistory.values)
            secondaryHistory = recent(monitor.uploadHistory.values)
            scale = monitor.networkScale.reference
        case .diskActivity:
            primary = monitor.disk?.readPerSecond ?? 0
            secondary = monitor.disk?.writePerSecond ?? 0
            history = recent(monitor.diskReadHistory.values)
            secondaryHistory = recent(monitor.diskWriteHistory.values)
            scale = monitor.diskScale.reference
        case .diskSpace:
            primary = monitor.disk?.usedFraction
            parts = primary.map { [$0] } ?? []
        case .chipTemperature, .ssdTemperature, .batteryTemperature:
            if let sensor = metric.temperatureSensor {
                primary = monitor.temperatures[sensor]
                history = recent(monitor.temperatureHistories[sensor]?.values ?? [])
            }
        }
    }

    /// Value as a share of 0...1 for rings and meters.
    public func fraction(for metric: StatusMetric) -> Double {
        guard let primary else { return 0 }
        switch metric.unit {
        case .fraction: return min(max(primary, 0), 1)
        case .celsius:
            let range = StatusMetricUnit.celsiusRange
            return min(max((primary - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
        case .rate: return Self.share(primary, of: scale)
        }
    }

    /// Second value (upload, write) as a share of the scale.
    public var secondaryFraction: Double { Self.share(secondary ?? 0, of: scale) }

    /// Recent swap as shares of the swap limit, for graphs.
    public func swapHistory(limit gigabytes: Double) -> [Double] {
        let limit = gigabytes * 1_073_741_824
        return secondaryHistory.map { Self.share($0, of: limit) }
    }

    /// Swap as a share of the item's swap limit, and whether it is above the limit.
    public func swap(limit gigabytes: Double) -> (fraction: Double, exceeds: Bool) {
        let limit = gigabytes * 1_073_741_824
        let used = secondary ?? 0
        return (Self.share(used, of: limit), limit > 0 && used > limit)
    }

    private static func share(_ value: Double, of scale: Double) -> Double {
        scale > 0 ? min(max(value / scale, 0), 1) : 0
    }

    /// Whether the value is at or above the item's threshold.
    public func exceedsThreshold(_ config: StatusItemConfig) -> Bool {
        guard config.thresholdEnabled, let primary else { return false }
        return primary >= config.threshold
    }
}
