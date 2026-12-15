import AppKit

/// Draws the menu bar item from the per-metric settings.
///
/// Each metric becomes one segment: left margin, label, visualization, number,
/// right margin. Every part has a fixed width measured from the widest value it can
/// show, so the item never changes width as numbers change and neighbouring menu
/// bar icons stay put. Colors resolve when the image is drawn, so the item follows
/// the menu bar's own light or dark appearance.
@MainActor
public enum StatusItemRenderer {
    private static let height: CGFloat = 22
    nonisolated private static let partSpacing: CGFloat = 4
    nonisolated private static let graphWidth: CGFloat = 34
    nonisolated private static let gaugeDiameter: CGFloat = 15

    /// The item's image: the drawn metrics, or the Lookout icon when none are shown.
    public static func render(items: [(metric: StatusMetric, config: StatusItemConfig)], snapshot: StatusSnapshot) -> NSImage {
        guard !items.isEmpty else { return icon }
        return image(items: items, snapshot: snapshot)
    }

    public static var icon: NSImage {
        let symbol = NSImage(systemSymbolName: "gauge.with.dots.needle.67percent",
                             accessibilityDescription: L10n.App.name) ?? NSImage()
        symbol.isTemplate = true
        return symbol
    }

    public static func image(items: [(metric: StatusMetric, config: StatusItemConfig)], snapshot: StatusSnapshot) -> NSImage {
        let segments = items.map { segment(for: $0.metric, config: $0.config, snapshot: snapshot) }
        let width = segments.reduce(0) { $0 + $1.width }

        let image = NSImage(size: NSSize(width: max(1, ceil(width)), height: height), flipped: false) { rect in
            var x: CGFloat = 0
            for segment in segments {
                segment.draw(NSRect(x: x, y: 0, width: segment.width, height: rect.height))
                x += segment.width
            }
            return true
        }
        image.cacheMode = .never
        image.isTemplate = false
        return image
    }

    // MARK: - Segment assembly

    private struct Part: Sendable {
        let width: CGFloat
        let draw: @Sendable (NSRect) -> Void
    }

    private static func segment(for metric: StatusMetric, config: StatusItemConfig, snapshot: StatusSnapshot) -> Part {
        var parts: [Part] = []
        if config.showsLabel {
            parts.append(label(metric.shortLabel))
        }
        if let visual = visualization(for: metric, config: config, snapshot: snapshot) {
            parts.append(visual)
        }
        if config.showsNumber {
            parts.append(number(for: metric, config: config, snapshot: snapshot))
        }

        let leading = CGFloat(config.leadingMargin)
        let trailing = CGFloat(config.trailingMargin)
        let content = parts.reduce(0) { $0 + $1.width } + partSpacing * CGFloat(max(parts.count - 1, 0))
        let finalParts = parts

        return Part(width: leading + content + trailing) { rect in
            var x = rect.minX + leading
            for part in finalParts {
                part.draw(NSRect(x: x, y: rect.minY, width: part.width, height: rect.height))
                x += part.width + partSpacing
            }
        }
    }

    // MARK: - Label and number

    private static func label(_ text: String) -> Part {
        let width = Text.width(text, size: 10, weight: .semibold)
        return Part(width: width) { rect in
            Text.draw(text, size: 10, weight: .semibold, color: .secondaryLabelColor, in: rect)
        }
    }

    private static func number(for metric: StatusMetric, config: StatusItemConfig, snapshot: StatusSnapshot) -> Part {
        let color = config.numberColor.flatMap(NSColor.init(hexString:)) ?? .labelColor

        if metric == .network {
            let down = "↓ " + Formatters.compactRate(snapshot.download)
            let up = "↑ " + Formatters.compactRate(snapshot.upload)
            let slot = Text.width("↓ " + Formatters.widestCompactRate, size: 12, weight: .regular)
            return Part(width: slot * 2 + partSpacing) { rect in
                Text.draw(down, size: 12, weight: .regular, color: color, alignment: .right,
                          in: NSRect(x: rect.minX, y: rect.minY, width: slot, height: rect.height))
                Text.draw(up, size: 12, weight: .regular, color: color, alignment: .right,
                          in: NSRect(x: rect.minX + slot + partSpacing, y: rect.minY, width: slot, height: rect.height))
            }
        }

        let value = Formatters.percent(snapshot.fraction(for: metric))
        let width = Text.width(Formatters.percent(1), size: 12, weight: .regular)
        return Part(width: width) { rect in
            Text.draw(value, size: 12, weight: .regular, color: color, alignment: .right, in: rect)
        }
    }

    // MARK: - Visualizations

    private static func visualization(for metric: StatusMetric, config: StatusItemConfig, snapshot: StatusSnapshot) -> Part? {
        let warning = snapshot.exceedsThreshold(config, for: metric)
        let custom = config.visualizationColor.flatMap(NSColor.init(hexString:))
        let override = warning ? NSColor(hexString: config.thresholdColor) ?? .systemRed : custom
        let color = override ?? PaletteColor.color(for: metric)
        let fraction = min(max(snapshot.fraction(for: metric), 0), 1)

        switch config.resolvedVisualization(for: metric) {
        case .none:
            return nil
        case .ring:
            return ring(fraction: fraction, color: color)
        case .pie:
            let wedges = override.map { [(fraction, $0)] } ?? defaultWedges(for: metric, snapshot)
            return pie(wedges)
        case .bars:
            return metric == .cpu
                ? historyBars(Array(snapshot.cpuHistory.suffix(StatusSnapshot.historyBars)), color: color)
                : meter(fraction: fraction, color: color)
        case .graph:
            switch metric {
            case .network:
                let peak = (snapshot.downloadHistory + snapshot.uploadHistory).max() ?? 0
                return graph([(snapshot.downloadHistory, color), (snapshot.uploadHistory, PaletteColor.upload)],
                             maximum: peak > 0 ? peak * 1.15 : 1)
            case .cpu:
                return graph([(snapshot.cpuHistory, color)], maximum: 1)
            default:
                return graph([(snapshot.memoryHistory, color)], maximum: 1)
            }
        }
    }

    private static func ring(fraction: Double, color: NSColor) -> Part {
        let diameter = gaugeDiameter
        return Part(width: diameter) { rect in
            let lineWidth: CGFloat = 2.5
            let circle = NSRect(x: rect.minX, y: rect.midY - diameter / 2, width: diameter, height: diameter)
                .insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            let track = NSBezierPath(ovalIn: circle)
            track.lineWidth = lineWidth
            NSColor.tertiaryLabelColor.setStroke()
            track.stroke()

            guard fraction > 0 else { return }
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: circle.midX, y: circle.midY), radius: circle.width / 2,
                          startAngle: 90, endAngle: 90 - CGFloat(fraction) * 360, clockwise: true)
            arc.lineWidth = lineWidth
            arc.lineCapStyle = .round
            color.setStroke()
            arc.stroke()
        }
    }

    private static func pie(_ wedges: [(Double, NSColor)]) -> Part {
        let diameter = gaugeDiameter
        return Part(width: diameter) { rect in
            let circle = NSRect(x: rect.minX, y: rect.midY - diameter / 2, width: diameter, height: diameter)
            NSColor.tertiaryLabelColor.setFill()
            NSBezierPath(ovalIn: circle).fill()

            let center = NSPoint(x: circle.midX, y: circle.midY)
            var start: CGFloat = 90
            for (fraction, color) in wedges where fraction > 0 {
                let sweep = CGFloat(min(fraction, 1)) * 360
                let path = NSBezierPath()
                path.move(to: center)
                path.appendArc(withCenter: center, radius: diameter / 2, startAngle: start,
                               endAngle: start - sweep, clockwise: true)
                path.close()
                color.setFill()
                path.fill()
                start -= sweep
            }
        }
    }

    private static func historyBars(_ history: [Double], color: NSColor) -> Part {
        let barWidth: CGFloat = 2.5
        let gap: CGFloat = 1
        let count = StatusSnapshot.historyBars
        return Part(width: CGFloat(count) * (barWidth + gap) - gap) { rect in
            let area = rect.insetBy(dx: 0, dy: 3)
            let offset = count - history.count
            for index in 0..<count {
                let x = area.minX + CGFloat(index) * (barWidth + gap)
                NSColor.quaternaryLabelColor.setFill()
                NSRect(x: x, y: area.minY, width: barWidth, height: area.height).fill()
                guard index >= offset else { continue }
                let value = min(max(history[index - offset], 0), 1)
                color.setFill()
                NSRect(x: x, y: area.minY, width: barWidth, height: max(1, area.height * value)).fill()
            }
        }
    }

    private static func meter(fraction: Double, color: NSColor) -> Part {
        Part(width: 4) { rect in
            let track = NSRect(x: rect.minX, y: rect.minY + 3, width: rect.width, height: rect.height - 6)
            NSColor.quaternaryLabelColor.setFill()
            NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
            color.setFill()
            let filled = NSRect(x: track.minX, y: track.minY, width: track.width, height: track.height * fraction)
            NSBezierPath(roundedRect: filled, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }

    /// Line graphs that fill in from the right as history grows, over a faint baseline.
    private static func graph(_ series: [([Double], NSColor)], maximum: Double) -> Part {
        Part(width: graphWidth) { rect in
            let area = rect.insetBy(dx: 0, dy: 4)
            NSColor.quaternaryLabelColor.setFill()
            NSRect(x: area.minX, y: area.minY, width: area.width, height: 1).fill()

            let slots = CGFloat(StatusSnapshot.graphSamples - 1)
            for (values, color) in series where values.count > 1 {
                let offset = CGFloat(StatusSnapshot.graphSamples - values.count)
                let path = NSBezierPath()
                for (index, value) in values.enumerated() {
                    let x = area.minX + (CGFloat(index) + offset) / slots * area.width
                    let y = area.minY + CGFloat(min(max(value / maximum, 0), 1)) * area.height
                    index == 0 ? path.move(to: NSPoint(x: x, y: y)) : path.line(to: NSPoint(x: x, y: y))
                }
                path.lineWidth = 1.5
                path.lineJoinStyle = .round
                color.setStroke()
                path.stroke()
            }
        }
    }

    /// Default pie: one wedge per part in its own color.
    private static func defaultWedges(for metric: StatusMetric, _ snapshot: StatusSnapshot) -> [(Double, NSColor)] {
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
    public static func color(for metric: StatusMetric) -> NSColor {
        switch metric {
        case .cpu: cpu
        case .memory: memory
        case .network: download
        case .disk: disk
        }
    }
}
