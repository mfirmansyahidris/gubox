import GuBoxCore
import GuBoxKit
import SwiftUI

/// The charge now and over the last 24 hours, and how worn the battery is.
struct BatteryCard: View {
    /// The card spans two columns, so the health fits beside the graph.
    let isWide: Bool
    @Environment(BatteryHistory.self) private var battery

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: L10n.Battery.title, symbol: "battery.75percent", tint: Palette.battery)
                if let status = battery.status {
                    if isWide {
                        HStack(alignment: .top, spacing: 24) {
                            VStack(alignment: .leading, spacing: 14) {
                                BigValue(value: Formatters.percent(status.level), caption: state(status))
                                health
                            }
                            .frame(width: 180)
                            history
                        }
                    } else {
                        BigValue(value: Formatters.percent(status.level), caption: state(status))
                        history
                        health
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var history: some View {
        if battery.isLoaded {
            VStack(alignment: .leading, spacing: 10) {
                BatteryChart(samples: battery.samples)
                    .frame(minHeight: 110)
                HStack(spacing: 14) {
                    Text(L10n.Battery.last24Hours).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    legend(L10n.Battery.onBattery, BatteryChart.opacity(onPower: false))
                    legend(L10n.Battery.pluggedIn, BatteryChart.opacity(onPower: true))
                }
            }
        } else {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, minHeight: 110)
        }
    }

    @ViewBuilder
    private var health: some View {
        if let health = battery.health {
            VStack(alignment: .leading, spacing: 6) {
                StatRow(label: L10n.Battery.health, value: Formatters.percent(health.capacity))
                StatRow(label: L10n.Battery.cycles, value: health.cycles.formatted())
                StatRow(label: L10n.Battery.condition, value: health.isNormal ? L10n.Battery.normal : L10n.Battery.service)
            }
        }
    }

    private func state(_ status: BatteryReader.Status) -> String {
        if status.isCharging { return L10n.Battery.charging }
        return status.onPower ? L10n.Battery.pluggedIn : L10n.Battery.onBattery
    }

    private func legend(_ label: String, _ opacity: Double) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(Palette.battery.opacity(opacity)).frame(width: 9, height: 9)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Charge from 0 to 100% over the last 24 hours, filled stronger while plugged in.
private struct BatteryChart: View {
    let samples: [BatterySample]

    static func opacity(onPower: Bool) -> Double { onPower ? 0.55 : 0.18 }

    private static let hoursHeight: CGFloat = 16
    private static let percentWidth: CGFloat = 34

    var body: some View {
        Canvas { context, size in
            guard let end = samples.last?.date else { return }
            let start = end - BatteryHistory.span
            let plot = CGSize(width: size.width - Self.percentWidth, height: size.height - Self.hoursHeight)
            func x(_ date: Date) -> CGFloat { date.timeIntervalSince(start) / BatteryHistory.span * plot.width }
            func y(_ level: Double) -> CGFloat { 1 + (plot.height - 2) * (1 - level) }

            for level in [0, 0.5, 1] {
                context.fill(Path(CGRect(x: 0, y: y(level) - 0.25, width: plot.width, height: 0.5)), with: .color(Palette.cardBorder))
                context.draw(label(Formatters.percent(level)), at: CGPoint(x: size.width, y: y(level)),
                             anchor: level == 1 ? .topTrailing : level == 0 ? .bottomTrailing : .trailing)
            }
            for hour in hours(from: start, to: end) {
                let text = context.resolve(label(hour.formatted(.dateTime.hour())))
                let half = text.measure(in: size).width / 2
                context.draw(text, at: CGPoint(x: min(max(x(hour), half), plot.width - half), y: size.height), anchor: .bottom)
            }
            for run in runs {
                guard let first = run.first, let last = run.last else { continue }
                var line = Path()
                line.addLines(run.map { CGPoint(x: x($0.date), y: y($0.level)) })
                var area = line
                area.addLine(to: CGPoint(x: x(last.date), y: y(0)))
                area.addLine(to: CGPoint(x: x(first.date), y: y(0)))
                area.closeSubpath()
                context.fill(area, with: .color(Palette.battery.opacity(Self.opacity(onPower: first.onPower))))
                context.stroke(line, with: .color(Palette.battery), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L10n.Battery.last24Hours)
        .accessibilityValue(range)
    }

    private func label(_ text: String) -> Text {
        Text(text).font(.caption2).foregroundStyle(.secondary)
    }

    /// Stretches on the charger and off it. Each one ends where the next begins.
    private var runs: [[BatterySample]] {
        var runs: [[BatterySample]] = []
        for sample in samples {
            if let current = runs.last?.first, current.onPower == sample.onPower {
                runs[runs.count - 1].append(sample)
            } else {
                if !runs.isEmpty { runs[runs.count - 1].append(sample) }
                runs.append([sample])
            }
        }
        return runs
    }

    /// 00:00, 06:00, 12:00 and 18:00.
    private func hours(from start: Date, to end: Date) -> [Date] {
        let midnight = Calendar.current.startOfDay(for: start)
        return (0...8).compactMap { Calendar.current.date(byAdding: .hour, value: $0 * 6, to: midnight) }
            .filter { $0 > start && $0 < end }
    }

    private var range: String {
        let levels = samples.map(\.level)
        guard let low = levels.min(), let high = levels.max() else { return "" }
        return "\(Formatters.percent(low)) – \(Formatters.percent(high))"
    }
}
