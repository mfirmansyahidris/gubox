import AppKit

/// Draws the menu bar item for every style except `.icon`.
///
/// Each metric is a segment with a fixed width measured from the widest possible
/// value, so the item never changes width as numbers change and neighbouring menu
/// bar icons stay put. Colors resolve when the image is drawn, so the item follows
/// the menu bar's own light or dark appearance.
@MainActor
enum StatusItemRenderer {
    private static let height: CGFloat = 22
    private static let segmentGap: CGFloat = 9

    static func image(style: StatusItemStyle, metrics: [StatusMetric], snapshot: StatusSnapshot) -> NSImage {
        let segments = metrics.map { segment(for: $0, style: style, snapshot: snapshot) }
        let width = segments.reduce(0) { $0 + $1.width } + segmentGap * CGFloat(max(segments.count - 1, 0))

        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { rect in
            var x: CGFloat = 0
            for segment in segments {
                segment.draw(NSRect(x: x, y: 0, width: segment.width, height: rect.height))
                x += segment.width + segmentGap
            }
            return true
        }
        image.cacheMode = .never
        image.isTemplate = false
        return image
    }

    // MARK: - Segments

    private struct Segment: Sendable {
        let width: CGFloat
        let draw: @Sendable (NSRect) -> Void
    }

    private static func segment(for metric: StatusMetric, style: StatusItemStyle, snapshot: StatusSnapshot) -> Segment {
        switch (metric, style) {
        case (.network, .text):
            return networkInline(snapshot)
        case (.network, _):
            return networkStacked(snapshot)
        case (_, .text):
            return labeledValue(metric.shortLabel, percent(for: metric, snapshot))
        case (_, .stacked):
            return stacked(metric, snapshot)
        case (_, .pie):
            return pie(metric, snapshot)
        case (_, .icon):
            return labeledValue(metric.shortLabel, percent(for: metric, snapshot))
        }
    }

    /// "CPU 23%" on one line.
    private static func labeledValue(_ label: String, _ value: String) -> Segment {
        let labelWidth = Text.width(label, size: 10, weight: .semibold)
        let valueWidth = Text.width("100%", size: 12, weight: .regular)
        return Segment(width: labelWidth + 4 + valueWidth) { rect in
            Text.draw(label, size: 10, weight: .semibold, color: .secondaryLabelColor,
                      in: NSRect(x: rect.minX, y: 0, width: labelWidth, height: rect.height))
            Text.draw(value, size: 12, weight: .regular, color: .labelColor, alignment: .right,
                      in: NSRect(x: rect.minX + labelWidth + 4, y: 0, width: valueWidth, height: rect.height))
        }
    }

    /// "↓ 2.4 MB/s ↑ 0.3 MB/s" on one line.
    private static func networkInline(_ snapshot: StatusSnapshot) -> Segment {
        let down = "↓ " + Formatters.compactRate(snapshot.download)
        let up = "↑ " + Formatters.compactRate(snapshot.upload)
        let slot = Text.width("↓ " + Formatters.widestCompactRate, size: 12, weight: .regular)
        return Segment(width: slot * 2 + 6) { rect in
            Text.draw(down, size: 12, weight: .regular, color: .labelColor, alignment: .right,
                      in: NSRect(x: rect.minX, y: 0, width: slot, height: rect.height))
            Text.draw(up, size: 12, weight: .regular, color: .labelColor, alignment: .right,
                      in: NSRect(x: rect.minX + slot + 6, y: 0, width: slot, height: rect.height))
        }
    }

    /// Upload over download, two small lines.
    private static func networkStacked(_ snapshot: StatusSnapshot) -> Segment {
        let up = "↑ " + Formatters.compactRate(snapshot.upload)
        let down = "↓ " + Formatters.compactRate(snapshot.download)
        let slot = Text.width("↓ " + Formatters.widestCompactRate, size: 9, weight: .medium)
        return Segment(width: slot) { rect in
            Text.draw(up, size: 9, weight: .medium, color: .labelColor, alignment: .right,
                      in: NSRect(x: rect.minX, y: rect.midY, width: slot, height: rect.height / 2))
            Text.draw(down, size: 9, weight: .medium, color: .labelColor, alignment: .right,
                      in: NSRect(x: rect.minX, y: 0, width: slot, height: rect.height / 2))
        }
    }

    /// Label over value, followed by a CPU history graph or a fill bar.
    private static func stacked(_ metric: StatusMetric, _ snapshot: StatusSnapshot) -> Segment {
        let label = metric.shortLabel
        let value = percent(for: metric, snapshot)
        let textWidth = max(Text.width(label, size: 9, weight: .medium), Text.width("100%", size: 9, weight: .semibold))
        let color = PaletteColor.color(for: metric)

        if metric == .cpu {
            let history = snapshot.cpuHistory
            let barWidth: CGFloat = 2.5
            let barGap: CGFloat = 1
            let graphWidth = CGFloat(StatusSnapshot.historyBars) * (barWidth + barGap) - barGap
            return Segment(width: textWidth + 4 + graphWidth) { rect in
                drawStackedText(label, value, in: NSRect(x: rect.minX, y: 0, width: textWidth, height: rect.height))
                let graph = NSRect(x: rect.minX + textWidth + 4, y: 3, width: graphWidth, height: rect.height - 6)
                let offset = StatusSnapshot.historyBars - history.count
                for index in 0..<StatusSnapshot.historyBars {
                    let x = graph.minX + CGFloat(index) * (barWidth + barGap)
                    NSColor.quaternaryLabelColor.setFill()
                    NSRect(x: x, y: graph.minY, width: barWidth, height: graph.height).fill()
                    guard index >= offset else { continue }
                    let fraction = min(max(history[index - offset], 0), 1)
                    color.setFill()
                    NSRect(x: x, y: graph.minY, width: barWidth, height: max(1, graph.height * fraction)).fill()
                }
            }
        }

        let fraction = fraction(for: metric, snapshot)
        let meterWidth: CGFloat = 4
        return Segment(width: textWidth + 4 + meterWidth) { rect in
            drawStackedText(label, value, in: NSRect(x: rect.minX, y: 0, width: textWidth, height: rect.height))
            let meter = NSRect(x: rect.minX + textWidth + 4, y: 3, width: meterWidth, height: rect.height - 6)
            NSColor.quaternaryLabelColor.setFill()
            NSBezierPath(roundedRect: meter, xRadius: 1.5, yRadius: 1.5).fill()
            color.setFill()
            let filled = NSRect(x: meter.minX, y: meter.minY, width: meter.width, height: meter.height * fraction)
            NSBezierPath(roundedRect: filled, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }

    /// Small pie with one colored wedge per part, then the total.
    private static func pie(_ metric: StatusMetric, _ snapshot: StatusSnapshot) -> Segment {
        let wedges = wedges(for: metric, snapshot)
        let value = percent(for: metric, snapshot)
        let diameter: CGFloat = 15
        let valueWidth = Text.width("100%", size: 11, weight: .regular)
        return Segment(width: diameter + 4 + valueWidth) { rect in
            let circle = NSRect(x: rect.minX, y: rect.midY - diameter / 2, width: diameter, height: diameter)
            drawPie(wedges, in: circle)
            Text.draw(value, size: 11, weight: .regular, color: .labelColor, alignment: .right,
                      in: NSRect(x: rect.minX + diameter + 4, y: 0, width: valueWidth, height: rect.height))
        }
    }

    // MARK: - Drawing helpers

    nonisolated private static func drawStackedText(_ label: String, _ value: String, in rect: NSRect) {
        Text.draw(label, size: 9, weight: .medium, color: .secondaryLabelColor,
                  in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2))
        Text.draw(value, size: 9, weight: .semibold, color: .labelColor,
                  in: NSRect(x: rect.minX, y: 0, width: rect.width, height: rect.height / 2))
    }

    nonisolated private static func drawPie(_ wedges: [(fraction: Double, color: NSColor)], in rect: NSRect) {
        NSColor.tertiaryLabelColor.setFill()
        NSBezierPath(ovalIn: rect).fill()

        let center = NSPoint(x: rect.midX, y: rect.midY)
        let radius = rect.width / 2
        var start: CGFloat = 90
        for wedge in wedges where wedge.fraction > 0 {
            let sweep = CGFloat(min(wedge.fraction, 1)) * 360
            let path = NSBezierPath()
            path.move(to: center)
            path.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: start - sweep, clockwise: true)
            path.close()
            wedge.color.setFill()
            path.fill()
            start -= sweep
        }
    }

    // MARK: - Values

    private static func percent(for metric: StatusMetric, _ snapshot: StatusSnapshot) -> String {
        Formatters.percent(fraction(for: metric, snapshot))
    }

    private static func fraction(for metric: StatusMetric, _ snapshot: StatusSnapshot) -> Double {
        switch metric {
        case .cpu: snapshot.cpuTotal
        case .memory: snapshot.memoryUsed
        case .disk: snapshot.diskUsed
        case .network: 0
        }
    }

    private static func wedges(for metric: StatusMetric, _ snapshot: StatusSnapshot) -> [(fraction: Double, color: NSColor)] {
        switch metric {
        case .cpu:
            [(snapshot.cpuUser, PaletteColor.cpu), (snapshot.cpuSystem, PaletteColor.cpuSystem)]
        case .memory:
            [(snapshot.memoryApp, PaletteColor.memory),
             (snapshot.memoryWired, PaletteColor.memoryWired),
             (snapshot.memoryCompressed, PaletteColor.memoryCompressed)]
        case .disk:
            [(snapshot.diskUsed, PaletteColor.disk)]
        case .network:
            []
        }
    }
}

// MARK: - Text

private enum Text {
    static func font(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func width(_ string: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
        ceil((string as NSString).size(withAttributes: [.font: font(size: size, weight: weight)]).width)
    }

    /// Draws one line vertically centred in `rect`.
    static func draw(
        _ string: String,
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        alignment: NSTextAlignment = .left,
        in rect: NSRect
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byClipping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font(size: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        let textHeight = (string as NSString).size(withAttributes: attributes).height
        let line = NSRect(x: rect.minX, y: rect.midY - textHeight / 2, width: rect.width, height: textHeight)
        (string as NSString).draw(in: line, withAttributes: attributes)
    }
}

extension PaletteColor {
    static func color(for metric: StatusMetric) -> NSColor {
        switch metric {
        case .cpu: cpu
        case .memory: memory
        case .network: download
        case .disk: disk
        }
    }
}
