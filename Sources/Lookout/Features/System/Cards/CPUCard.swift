import LookoutCore
import LookoutKit
import SwiftUI

struct CPUCard: View {
    @Environment(SystemMonitor.self) private var monitor
    @AppStorage("metricStyle.cpu") private var style: MetricDisplayStyle = .ring

    var body: some View {
        MetricCard(
            title: L10n.Metric.cpu,
            symbol: "cpu",
            tint: Palette.cpu,
            style: $style,
            supportedStyles: [.number, .ring, .graph, .bars]
        ) { style in
            switch style {
            case .number: numberView
            case .ring: ringView
            case .graph: graphView
            case .bars: barsView
            }
        }
    }

    private var cpu: CPUUsage { monitor.cpu }

    private var numberView: some View {
        VStack(alignment: .leading, spacing: 10) {
            BigValue(value: Formatters.percent(cpu.total), caption: L10n.CPU.cores(monitor.info.logicalCores))
            breakdown
        }
    }

    private var ringView: some View {
        HStack(spacing: 20) {
            RingGauge(value: cpu.total, tint: Palette.cpu)
                .frame(width: 110, height: 110)
            breakdown
        }
    }

    private var graphView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Formatters.percent(cpu.total))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Sparkline(
                series: [SparklineSeries(id: "cpu", values: monitor.cpuHistory.values, tint: Palette.cpu)],
                maximum: 1
            )
            .frame(height: 96)
        }
    }

    private var barsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            BarMeter(segments: [
                BarSegment(id: "user", label: L10n.CPU.user, value: cpu.user, tint: Palette.cpu,
                           detail: Formatters.percent(cpu.user)),
                BarSegment(id: "system", label: L10n.CPU.system, value: cpu.system, tint: Palette.cpuSystem,
                           detail: Formatters.percent(cpu.system))
            ])
            Text(L10n.CPU.perCore)
                .font(.caption)
                .foregroundStyle(.secondary)
            CoreGrid(values: cpu.perCore, tint: Palette.cpu)
        }
    }

    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 6) {
            StatRow(label: L10n.CPU.user, value: Formatters.percent(cpu.user), tint: Palette.cpu)
            StatRow(label: L10n.CPU.system, value: Formatters.percent(cpu.system), tint: Palette.cpuSystem)
            StatRow(label: L10n.CPU.idle, value: Formatters.percent(1 - cpu.total), tint: Palette.track)
        }
    }
}
