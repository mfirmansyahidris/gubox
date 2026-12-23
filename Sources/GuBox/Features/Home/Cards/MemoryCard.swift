import GuBoxCore
import GuBoxKit
import SwiftUI

struct MemoryCard: View {
    @Environment(SystemMonitor.self) private var monitor
    @AppStorage("metricStyle.memory") private var style: MetricDisplayStyle = .ring

    var body: some View {
        MetricCard(
            title: L10n.Metric.memory,
            symbol: "memorychip",
            tint: Palette.memory,
            style: $style,
            supportedStyles: [.number, .ring, .graph, .bars]
        ) { style in
            if let memory = monitor.memory {
                switch style {
                case .number: numberView(memory)
                case .ring: ringView(memory)
                case .graph: graphView(memory)
                case .bars: barsView(memory)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func numberView(_ memory: MemoryUsage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            BigValue(
                value: Formatters.memory(memory.used),
                caption: L10n.Memory.usedOfTotal(Formatters.percent(memory.usedFraction), Formatters.memory(memory.total))
            )
            StatRow(label: L10n.Memory.free, value: Formatters.memory(memory.free))
            StatRow(label: L10n.Memory.swap, value: Formatters.memory(memory.swapUsed))
        }
    }

    private func ringView(_ memory: MemoryUsage) -> some View {
        HStack(spacing: 20) {
            RingGauge(value: memory.usedFraction, tint: Palette.memory)
                .frame(width: 110, height: 110)
            breakdown(memory)
        }
    }

    private func graphView(_ memory: MemoryUsage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(Formatters.memory(memory.used))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                Text(Formatters.percent(memory.usedFraction))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Sparkline(
                series: [SparklineSeries(id: "memory", values: monitor.memoryHistory.values, tint: Palette.memory)],
                maximum: 1
            )
            .frame(height: 96)
        }
    }

    private func barsView(_ memory: MemoryUsage) -> some View {
        let total = Double(max(memory.total, 1))
        return VStack(alignment: .leading, spacing: 12) {
            BarMeter(segments: [
                BarSegment(id: "app", label: L10n.Memory.app, value: Double(memory.app) / total,
                           tint: Palette.memory, detail: Formatters.memory(memory.app)),
                BarSegment(id: "wired", label: L10n.Memory.wired, value: Double(memory.wired) / total,
                           tint: Palette.memoryWired, detail: Formatters.memory(memory.wired)),
                BarSegment(id: "compressed", label: L10n.Memory.compressed, value: Double(memory.compressed) / total,
                           tint: Palette.memoryCompressed, detail: Formatters.memory(memory.compressed))
            ])
            StatRow(label: L10n.Memory.free, value: Formatters.memory(memory.free))
            StatRow(label: L10n.Memory.swap, value: Formatters.memory(memory.swapUsed))
        }
    }

    private func breakdown(_ memory: MemoryUsage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            StatRow(label: L10n.Memory.app, value: Formatters.memory(memory.app), tint: Palette.memory)
            StatRow(label: L10n.Memory.wired, value: Formatters.memory(memory.wired), tint: Palette.memoryWired)
            StatRow(label: L10n.Memory.compressed, value: Formatters.memory(memory.compressed),
                    tint: Palette.memoryCompressed)
            StatRow(label: L10n.Memory.cached, value: Formatters.memory(memory.cached), tint: Palette.track)
            StatRow(label: L10n.Memory.swap, value: Formatters.memory(memory.swapUsed), tint: Palette.swap)
        }
    }
}
