/// How the menu bar item draws itself.
enum StatusItemStyle: String, CaseIterable, Identifiable {
    case icon
    case text
    case stacked
    case pie

    var id: String { rawValue }

    var title: String {
        switch self {
        case .icon: L10n.StatusItem.styleIcon
        case .text: L10n.StatusItem.styleText
        case .stacked: L10n.StatusItem.styleStacked
        case .pie: L10n.StatusItem.stylePie
        }
    }
}

/// A metric that can appear in the menu bar item. Order of `allCases` is display order.
enum StatusMetric: String, CaseIterable, Identifiable {
    case cpu
    case memory
    case network
    case disk

    var id: String { rawValue }

    /// Long name, used in Settings.
    var title: String {
        switch self {
        case .cpu: L10n.Metric.cpu
        case .memory: L10n.Metric.memory
        case .network: L10n.Metric.network
        case .disk: L10n.Metric.disk
        }
    }

    /// Short label drawn in the menu bar.
    var shortLabel: String {
        switch self {
        case .cpu: L10n.StatusItem.labelCPU
        case .memory: L10n.StatusItem.labelMemory
        case .network: L10n.StatusItem.labelNetwork
        case .disk: L10n.StatusItem.labelDisk
        }
    }
}
