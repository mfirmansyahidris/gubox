/// A metric that can appear in the menu bar item. Order of `allCases` is display order.
public enum StatusMetric: String, CaseIterable, Identifiable, Codable, Sendable {
    case cpu
    case memory
    case network
    case disk

    public var id: String { rawValue }

    /// Long name, used in Settings.
    public var title: String {
        switch self {
        case .cpu: L10n.Metric.cpu
        case .memory: L10n.Metric.memory
        case .network: L10n.Metric.network
        case .disk: L10n.Metric.disk
        }
    }

    /// Short label drawn in the menu bar.
    public var shortLabel: String {
        switch self {
        case .cpu: L10n.StatusItem.labelCPU
        case .memory: L10n.StatusItem.labelMemory
        case .network: L10n.StatusItem.labelNetwork
        case .disk: L10n.StatusItem.labelDisk
        }
    }

    public var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        }
    }

    /// Visualizations that make sense for this metric. Network has no maximum, so no
    /// ring, bars or pie; disk usage barely moves, so no graph.
    public var supportedVisualizations: [StatusVisualization] {
        switch self {
        case .cpu, .memory: [.none, .ring, .graph, .bars, .pie]
        case .network: [.none, .graph]
        case .disk: [.none, .ring, .bars, .pie]
        }
    }

    /// Network thresholds are a download speed; the others are a share of 0...1.
    public var usesRateThreshold: Bool { self == .network }

    /// Download speeds offered as a network threshold, in bytes per second.
    public static let rateThresholds: [Double] = [1, 5, 10, 25, 50, 100, 250, 500].map { $0 * 1_000_000 }
}

/// Optional graphic drawn for a metric in the menu bar.
public enum StatusVisualization: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case ring
    case graph
    case bars
    case pie

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: L10n.StatusItem.vizNone
        case .ring: L10n.StatusItem.vizRing
        case .graph: L10n.StatusItem.vizGraph
        case .bars: L10n.StatusItem.vizBars
        case .pie: L10n.StatusItem.vizPie
        }
    }
}

/// Everything the user can set for one metric in the menu bar item.
/// Colors are `#RRGGBB` strings; nil means the adaptive default.
public struct StatusItemConfig: Codable, Equatable, Sendable {
    public var isVisible: Bool
    public var showsLabel: Bool = true
    public var showsNumber: Bool = true
    public var visualization: StatusVisualization = .none
    public var numberColor: String?
    public var visualizationColor: String?
    public var leadingMargin: Double = 4
    public var trailingMargin: Double = 4
    public var thresholdEnabled: Bool = false
    /// A share of 0...1, or bytes per second for network.
    public var threshold: Double
    public var thresholdColor: String = StatusItemConfig.defaultThresholdColor

    public static let defaultThresholdColor = "#E24B4A"
    public static let marginRange: ClosedRange<Double> = 0...20

    public static func defaults(for metric: StatusMetric) -> StatusItemConfig {
        switch metric {
        case .cpu:
            StatusItemConfig(isVisible: true, thresholdEnabled: true, threshold: 0.8)
        case .memory:
            StatusItemConfig(isVisible: true, thresholdEnabled: true, threshold: 0.85)
        case .network:
            StatusItemConfig(isVisible: true, showsLabel: false, threshold: 10_000_000)
        case .disk:
            StatusItemConfig(isVisible: false, thresholdEnabled: true, threshold: 0.9)
        }
    }

    /// Visualization actually drawn, falling back to none if the metric does not support it.
    public func resolvedVisualization(for metric: StatusMetric) -> StatusVisualization {
        metric.supportedVisualizations.contains(visualization) ? visualization : .none
    }

    /// True when at least one part (label, number or visualization) would be drawn.
    public func hasContent(for metric: StatusMetric) -> Bool {
        showsLabel || showsNumber || resolvedVisualization(for: metric) != .none
    }
}
