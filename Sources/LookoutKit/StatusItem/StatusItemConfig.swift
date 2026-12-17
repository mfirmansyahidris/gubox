import LookoutCore

/// Information that can be shown as a menu bar item. Users add the ones they want
/// from this catalog; `allCases` is the order the catalog lists them in.
public enum StatusMetric: String, CaseIterable, Identifiable, Codable, Sendable {
    case cpu
    case memory
    case network
    case diskActivity
    case diskSpace
    case chipTemperature
    case ssdTemperature
    case batteryTemperature

    public var id: String { rawValue }

    /// Items a fresh install shows, in order.
    public static let defaultItems: [StatusMetric] = [.cpu, .memory, .network]

    /// Long name, used in Settings.
    public var title: String {
        switch self {
        case .cpu: L10n.Metric.cpu
        case .memory: L10n.Metric.memory
        case .network: L10n.Metric.network
        case .diskActivity: L10n.Metric.diskActivity
        case .diskSpace: L10n.Metric.diskSpace
        case .chipTemperature: L10n.Metric.chipTemperature
        case .ssdTemperature: L10n.Metric.ssdTemperature
        case .batteryTemperature: L10n.Metric.batteryTemperature
        }
    }

    /// Short label drawn in the menu bar.
    public var shortLabel: String {
        switch self {
        case .cpu: L10n.StatusItem.labelCPU
        case .memory: L10n.StatusItem.labelMemory
        case .network: L10n.StatusItem.labelNetwork
        case .diskActivity: L10n.StatusItem.labelDiskActivity
        case .diskSpace: L10n.StatusItem.labelDiskSpace
        case .chipTemperature: L10n.StatusItem.labelChipTemperature
        case .ssdTemperature: L10n.StatusItem.labelSSDTemperature
        case .batteryTemperature: L10n.StatusItem.labelBatteryTemperature
        }
    }

    public var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "network"
        case .diskActivity: "internaldrive"
        case .diskSpace: "externaldrive"
        case .chipTemperature: "thermometer.medium"
        case .ssdTemperature: "thermometer.low"
        case .batteryTemperature: "battery.75percent"
        }
    }

    /// The sensor group a temperature item reads.
    public var temperatureSensor: TemperatureSensor? {
        switch self {
        case .chipTemperature: .chip
        case .ssdTemperature: .ssd
        case .batteryTemperature: .battery
        default: nil
        }
    }

    /// How the value and its threshold are measured.
    public var unit: StatusMetricUnit {
        switch self {
        case .cpu, .memory, .diskSpace: .fraction
        case .network, .diskActivity: .rate
        case .chipTemperature, .ssdTemperature, .batteryTemperature: .celsius
        }
    }

    /// Visualizations that make sense for this metric. Rates have no maximum, so
    /// no ring, bars or pie; disk space barely moves, so no graph.
    public var supportedVisualizations: [StatusVisualization] {
        switch self {
        case .cpu, .memory: [.none, .ring, .graph, .bars, .pie]
        case .network, .diskActivity: [.none, .ring, .graph]
        case .diskSpace: [.none, .ring, .bars, .pie]
        case .chipTemperature, .ssdTemperature, .batteryTemperature: [.none, .ring, .graph]
        }
    }
}

public enum StatusMetricUnit: Sendable {
    /// A share of 0...1.
    case fraction
    /// Bytes per second; the threshold applies to the first value (download or read).
    case rate
    /// Degrees Celsius.
    case celsius

    /// Rates offered as a threshold, in bytes per second.
    public static let rateThresholds: [Double] = [1, 5, 10, 25, 50, 100, 250, 500, 1000].map { $0 * 1_000_000 }
    /// Temperature range of a ring and of the threshold slider.
    public static let celsiusRange: ClosedRange<Double> = 30...110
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

/// Text and graphic size of one item.
public enum StatusItemSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .small: L10n.StatusItem.sizeSmall
        case .medium: L10n.StatusItem.sizeMedium
        case .large: L10n.StatusItem.sizeLarge
        }
    }

    public var scale: Double {
        switch self {
        case .small: 0.85
        case .medium: 1
        case .large: 1.2
        }
    }
}

/// What appears when the pointer rests on an item.
public enum StatusHoverStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case tooltip
    case card

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: L10n.StatusItem.hoverNone
        case .tooltip: L10n.StatusItem.hoverTooltip
        case .card: L10n.StatusItem.hoverCard
        }
    }
}

/// Everything the user can set for one menu bar item.
/// Colors are `#RRGGBB` strings; nil means the adaptive default.
public struct StatusItemConfig: Codable, Equatable, Sendable {
    public var isVisible: Bool = true
    public var showsLabel: Bool = true
    public var showsNumber: Bool = true
    public var visualization: StatusVisualization = .none
    public var numberColor: String?
    public var visualizationColor: String?
    public var leadingMargin: Double = 4
    public var trailingMargin: Double = 4
    /// Space between the label, the visualization and the number, in points.
    public var partSpacing: Double = StatusItemConfig.defaultPartSpacing
    public var size: StatusItemSize = .medium
    /// Point size of the number; nil follows `size`. Two stacked values cap at
    /// `stackedTextSizeLimit` so both lines fit in the menu bar.
    public var textSize: Int?
    public var hover: StatusHoverStyle = .card
    public var thresholdEnabled: Bool = false
    /// In the metric's unit: a share of 0...1, bytes per second, or °C.
    public var threshold: Double
    public var thresholdColor: String = StatusItemConfig.defaultThresholdColor
    /// Swap, in GB, for a full turn of swap on the memory ring; above it the ring shows "!".
    public var swapLimit: Double = StatusItemConfig.defaultSwapLimit
    /// Temperatures: color the visualization from green through yellow to red by how close
    /// the reading is to the threshold, instead of one fixed color.
    public var followsTemperature: Bool = true
    /// Upload or write color of network and disk activity; nil means the default.
    public var secondaryColor: String?
    /// Swap and memory-swap overlap colors on the memory ring; nil means the default.
    public var swapColor: String?
    public var swapOverlapColor: String?

    public static let defaultThresholdColor = "#E24B4A"
    public static let marginRange: ClosedRange<Double> = 0...20
    public static let partSpacingRange: ClosedRange<Double> = 0...12
    public static let defaultPartSpacing: Double = 3
    public static let textSizes = Array(8...15)
    public static let stackedTextSizeLimit = 11
    /// About an eighth of 16 GB: macOS always swaps a little, but more than this for long
    /// means memory is short and the SSD is taking heavy writes.
    public static let defaultSwapLimit: Double = 2
    public static let swapLimitRange: ClosedRange<Double> = 0.1...512

    public init(threshold: Double) {
        self.threshold = threshold
    }

    public static func defaults(for metric: StatusMetric) -> StatusItemConfig {
        var config: StatusItemConfig
        switch metric {
        case .cpu: config = StatusItemConfig(threshold: 0.8)
        case .memory: config = StatusItemConfig(threshold: 0.85)
        case .diskSpace: config = StatusItemConfig(threshold: 0.9)
        case .network, .diskActivity: config = StatusItemConfig(threshold: 50_000_000)
        case .chipTemperature: config = StatusItemConfig(threshold: 90)
        case .ssdTemperature: config = StatusItemConfig(threshold: 70)
        case .batteryTemperature: config = StatusItemConfig(threshold: 45)
        }
        config.thresholdEnabled = metric.unit != .rate
        config.showsLabel = metric != .network
        return config
    }

    /// Visualization actually drawn, falling back to none if the metric does not support it.
    public func resolvedVisualization(for metric: StatusMetric) -> StatusVisualization {
        metric.supportedVisualizations.contains(visualization) ? visualization : .none
    }

    /// True when at least one part (label, number or visualization) would be drawn.
    public func hasContent(for metric: StatusMetric) -> Bool {
        showsLabel || showsNumber || resolvedVisualization(for: metric) != .none
    }

    // Decoding tolerates settings saved by older versions, which lack newer fields.
    private enum CodingKeys: String, CodingKey {
        case isVisible, showsLabel, showsNumber, visualization, numberColor, visualizationColor
        case leadingMargin, trailingMargin, partSpacing, size, textSize, hover, thresholdEnabled, threshold, thresholdColor, swapLimit, swapColor, swapOverlapColor, secondaryColor, followsTemperature
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        threshold = try c.decode(Double.self, forKey: .threshold)
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        showsLabel = try c.decodeIfPresent(Bool.self, forKey: .showsLabel) ?? true
        showsNumber = try c.decodeIfPresent(Bool.self, forKey: .showsNumber) ?? true
        visualization = try c.decodeIfPresent(StatusVisualization.self, forKey: .visualization) ?? .none
        numberColor = try c.decodeIfPresent(String.self, forKey: .numberColor)
        visualizationColor = try c.decodeIfPresent(String.self, forKey: .visualizationColor)
        leadingMargin = try c.decodeIfPresent(Double.self, forKey: .leadingMargin) ?? 4
        trailingMargin = try c.decodeIfPresent(Double.self, forKey: .trailingMargin) ?? 4
        partSpacing = try c.decodeIfPresent(Double.self, forKey: .partSpacing) ?? Self.defaultPartSpacing
        size = try c.decodeIfPresent(StatusItemSize.self, forKey: .size) ?? .medium
        textSize = try c.decodeIfPresent(Int.self, forKey: .textSize)
        hover = try c.decodeIfPresent(StatusHoverStyle.self, forKey: .hover) ?? .card
        thresholdEnabled = try c.decodeIfPresent(Bool.self, forKey: .thresholdEnabled) ?? false
        thresholdColor = try c.decodeIfPresent(String.self, forKey: .thresholdColor) ?? Self.defaultThresholdColor
        swapLimit = try c.decodeIfPresent(Double.self, forKey: .swapLimit) ?? Self.defaultSwapLimit
        swapColor = try c.decodeIfPresent(String.self, forKey: .swapColor)
        secondaryColor = try c.decodeIfPresent(String.self, forKey: .secondaryColor)
        followsTemperature = try c.decodeIfPresent(Bool.self, forKey: .followsTemperature) ?? true
        swapOverlapColor = try c.decodeIfPresent(String.self, forKey: .swapOverlapColor)
    }
}

/// One item in the user's menu bar list.
public struct StatusItemEntry: Codable, Equatable, Sendable, Identifiable {
    public var metric: StatusMetric
    public var config: StatusItemConfig

    public var id: StatusMetric { metric }

    public init(metric: StatusMetric, config: StatusItemConfig? = nil) {
        self.metric = metric
        self.config = config ?? .defaults(for: metric)
    }
}

/// How Lookout's metrics sit in the menu bar.
public enum StatusItemLayout: String, CaseIterable, Identifiable, Sendable {
    /// One item holding every metric. Lookout sets the gap between them, and the
    /// panel shows all of them.
    case grouped
    /// One item per metric. Each can be ⌘-dragged on its own; macOS adds its own
    /// spacing between them, and each opens a panel for its metric.
    case separate

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .grouped: L10n.StatusItem.layoutGrouped
        case .separate: L10n.StatusItem.layoutSeparate
        }
    }

    /// Gap between metrics in a grouped item, in points.
    public static let gapRange = 0...16
    public static let defaultGap = 6
}
