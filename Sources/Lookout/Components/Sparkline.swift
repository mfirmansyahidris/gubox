import LookoutKit
import SwiftUI

/// One line in a `Sparkline`.
struct SparklineSeries: Identifiable {
    let id: String
    let values: [Double]
    let tint: Color
}

/// Lightweight line graph for recent history. Draws all series against one shared scale.
struct Sparkline: View {
    let series: [SparklineSeries]
    /// Fixed top of the scale (1 for fractions). When nil the largest value is used.
    var maximum: Double?
    /// Number of samples the x axis spans, so a short history grows in from the right.
    var capacity: Int = SystemMonitor.historyLength

    var body: some View {
        Canvas { context, size in
            let top = scaleTop
            for line in series where line.values.count > 1 {
                let path = linePath(for: line.values, in: size, top: top)
                var area = path
                if let lastX = xPosition(line.values.count - 1, line.values.count, size.width),
                   let firstX = xPosition(0, line.values.count, size.width) {
                    area.addLine(to: CGPoint(x: lastX, y: size.height))
                    area.addLine(to: CGPoint(x: firstX, y: size.height))
                    area.closeSubpath()
                }
                context.fill(area, with: .color(line.tint.opacity(0.12)))
                context.stroke(path, with: .color(line.tint), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }

    private var scaleTop: Double {
        if let maximum { return maximum }
        let peak = series.flatMap(\.values).max() ?? 0
        return peak > 0 ? peak * 1.15 : 1
    }

    private func linePath(for values: [Double], in size: CGSize, top: Double) -> Path {
        var path = Path()
        for (index, value) in values.enumerated() {
            guard let x = xPosition(index, values.count, size.width) else { continue }
            let y = size.height - CGFloat(min(value / top, 1)) * size.height
            let point = CGPoint(x: x, y: y)
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        return path
    }

    private func xPosition(_ index: Int, _ count: Int, _ width: CGFloat) -> CGFloat? {
        let slots = max(capacity, count) - 1
        guard slots > 0 else { return nil }
        let offset = slots - (count - 1)
        return CGFloat(index + offset) / CGFloat(slots) * width
    }
}
