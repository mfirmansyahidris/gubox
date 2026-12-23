import LookoutKit

/// How a metric card draws its value. Each card supports a subset of these.
enum MetricDisplayStyle: String, CaseIterable, Identifiable {
    case number
    case ring
    case graph
    case bars

    var id: String { rawValue }

    var title: String {
        switch self {
        case .number: L10n.Style.number
        case .ring: L10n.Style.ring
        case .graph: L10n.Style.graph
        case .bars: L10n.Style.bars
        }
    }

    var symbol: String {
        switch self {
        case .number: "textformat.123"
        case .ring: "chart.pie"
        case .graph: "chart.xyaxis.line"
        case .bars: "chart.bar.xaxis"
        }
    }
}
