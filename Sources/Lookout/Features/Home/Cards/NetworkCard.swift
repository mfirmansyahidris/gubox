import LookoutCore
import LookoutKit
import SwiftUI

/// Network has no natural maximum, so it offers number and graph styles only.
struct NetworkCard: View {
    @Environment(SystemMonitor.self) private var monitor
    @AppStorage("metricStyle.network") private var style: MetricDisplayStyle = .graph

    var body: some View {
        MetricCard(
            title: L10n.Metric.network,
            symbol: "network",
            tint: Palette.download,
            style: $style,
            supportedStyles: [.number, .graph]
        ) { style in
            switch style {
            case .graph: graphView
            default: numberView
            }
        }
    }

    private var network: NetworkThroughput { monitor.network }

    private var numberView: some View {
        VStack(alignment: .leading, spacing: 12) {
            rateLine(symbol: "arrow.down", label: L10n.Network.download,
                     value: network.downloadPerSecond, tint: Palette.download)
            rateLine(symbol: "arrow.up", label: L10n.Network.upload,
                     value: network.uploadPerSecond, tint: Palette.upload)
            totals
        }
    }

    private var graphView: some View {
        VStack(alignment: .leading, spacing: 8) {
            StatRow(label: L10n.Network.download, value: Formatters.rate(network.downloadPerSecond),
                    tint: Palette.download)
            StatRow(label: L10n.Network.upload, value: Formatters.rate(network.uploadPerSecond),
                    tint: Palette.upload)
            Sparkline(series: [
                SparklineSeries(id: "down", values: monitor.downloadHistory.values, tint: Palette.download),
                SparklineSeries(id: "up", values: monitor.uploadHistory.values, tint: Palette.upload)
            ])
            .frame(height: 84)
        }
    }

    private func rateLine(symbol: String, label: String, value: Double, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityLabel(label)
            Text(Formatters.rate(value))
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }

    private var totals: some View {
        Text(L10n.Network.totalSinceBoot(
            down: Formatters.storage(network.totalDownloaded),
            up: Formatters.storage(network.totalUploaded)
        ))
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
