import LookoutCore
import LookoutKit
import SwiftUI

struct DiskCard: View {
    @Environment(SystemMonitor.self) private var monitor
    @AppStorage("metricStyle.disk") private var style: MetricDisplayStyle = .bars

    var body: some View {
        MetricCard(
            title: L10n.Metric.disk,
            symbol: "internaldrive",
            tint: Palette.disk,
            style: $style,
            supportedStyles: [.number, .ring, .graph, .bars]
        ) { style in
            if let disk = monitor.disk {
                switch style {
                case .number: numberView(disk)
                case .ring: ringView(disk)
                case .graph: graphView(disk)
                case .bars: barsView(disk)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func numberView(_ disk: DiskUsage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            BigValue(
                value: Formatters.storage(disk.availableCapacity),
                caption: L10n.Disk.freeOfTotal(Formatters.storage(disk.availableCapacity),
                                               Formatters.storage(disk.totalCapacity))
            )
            throughput(disk)
        }
    }

    private func ringView(_ disk: DiskUsage) -> some View {
        HStack(spacing: 20) {
            RingGauge(value: disk.usedFraction, tint: Palette.disk)
                .frame(width: 110, height: 110)
            VStack(alignment: .leading, spacing: 6) {
                StatRow(label: L10n.Disk.used, value: Formatters.storage(disk.usedCapacity), tint: Palette.disk)
                StatRow(label: L10n.Memory.free, value: Formatters.storage(disk.availableCapacity), tint: Palette.track)
                throughput(disk)
            }
        }
    }

    private func graphView(_ disk: DiskUsage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            throughput(disk)
            Sparkline(series: [
                SparklineSeries(id: "read", values: monitor.diskReadHistory.values, tint: Palette.disk),
                SparklineSeries(id: "write", values: monitor.diskWriteHistory.values, tint: Palette.diskWrite)
            ])
            .frame(height: 84)
        }
    }

    private func barsView(_ disk: DiskUsage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Disk.freeOfTotal(Formatters.storage(disk.availableCapacity),
                                       Formatters.storage(disk.totalCapacity)))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            BarMeter(segments: [
                BarSegment(id: "used", label: L10n.Disk.used, value: disk.usedFraction, tint: Palette.disk,
                           detail: Formatters.percent(disk.usedFraction))
            ])
            throughput(disk)
        }
    }

    private func throughput(_ disk: DiskUsage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            StatRow(label: L10n.Disk.read, value: Formatters.rate(disk.readPerSecond), tint: Palette.disk)
            StatRow(label: L10n.Disk.write, value: Formatters.rate(disk.writePerSecond), tint: Palette.diskWrite)
        }
    }
}
