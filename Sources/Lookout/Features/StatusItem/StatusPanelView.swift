import LookoutCore
import SwiftUI

/// Mini dashboard shown when the menu bar item is clicked.
struct StatusPanelView: View {
    @Environment(SystemMonitor.self) private var monitor
    let openDashboard: (AppSection?) -> Void
    let quit: () -> Void

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            LazyVGrid(columns: columns, spacing: 8) {
                cpuTile
                memoryTile
                networkTile
                diskTile
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.App.name).font(.headline)
            Spacer()
            Text(monitor.info.chip)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var cpuTile: some View {
        PanelTile(title: L10n.Metric.cpu, value: Formatters.percent(monitor.cpu.total)) {
            Sparkline(series: [SparklineSeries(id: "cpu", values: monitor.cpuHistory.values, tint: Palette.cpu)],
                      maximum: 1)
        }
    }

    private var memoryTile: some View {
        PanelTile(title: L10n.Metric.memory,
                  value: monitor.memory.map { Formatters.percent($0.usedFraction) } ?? "–") {
            Sparkline(series: [SparklineSeries(id: "memory", values: monitor.memoryHistory.values, tint: Palette.memory)],
                      maximum: 1)
        }
    }

    private var networkTile: some View {
        PanelTile(title: L10n.Metric.network,
                  value: "↓ " + Formatters.compactRate(monitor.network.downloadPerSecond),
                  caption: "↑ " + Formatters.compactRate(monitor.network.uploadPerSecond)) {
            Sparkline(series: [
                SparklineSeries(id: "down", values: monitor.downloadHistory.values, tint: Palette.download),
                SparklineSeries(id: "up", values: monitor.uploadHistory.values, tint: Palette.upload)
            ])
        }
    }

    private var diskTile: some View {
        PanelTile(title: L10n.Metric.disk,
                  value: monitor.disk.map { L10n.Disk.free(Formatters.storage($0.availableCapacity)) } ?? "–",
                  caption: monitor.disk.map { Formatters.percent($0.usedFraction) }) {
            BarMeter(segments: [
                BarSegment(id: "used", label: L10n.Disk.used, value: monitor.disk?.usedFraction ?? 0, tint: Palette.disk)
            ], height: 6, showsLegend: false)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private var footer: some View {
        HStack {
            Button(L10n.Panel.openDashboard) { openDashboard(nil) }
                .keyboardShortcut(.defaultAction)
            Spacer()
            Button {
                openDashboard(.settings)
            } label: {
                Image(systemName: "gearshape")
            }
            .help(L10n.Panel.settings)
            .accessibilityLabel(L10n.Panel.settings)
            Button(L10n.Panel.quit, action: quit)
        }
        .controlSize(.small)
    }
}

/// One tile in the panel: title, value, optional caption and a small visual.
private struct PanelTile<Visual: View>: View {
    let title: String
    let value: String
    var caption: String?
    @ViewBuilder let visual: () -> Visual

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            visual()
                .frame(height: 28)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}
