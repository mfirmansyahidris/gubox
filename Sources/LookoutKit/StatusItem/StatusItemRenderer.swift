import AppKit

/// Draws one menu bar item from its settings.
///
/// An item is: left margin, label, visualization, number, right margin. Every part
/// has a fixed width measured from the widest value it can show, so an item never
/// changes width as numbers change and neighbouring menu bar icons stay put. Colors
/// resolve when the image is drawn, so the item follows the menu bar's appearance.
@MainActor
public enum StatusItemRenderer {
    private static let height: CGFloat = 22

    /// Lookout's own icon, used when no item is shown.
    public static var icon: NSImage {
        let symbol = NSImage(systemSymbolName: "gauge.with.dots.needle.67percent",
                             accessibilityDescription: L10n.App.name) ?? NSImage()
        symbol.isTemplate = true
        return symbol
    }

    public static func image(for entry: StatusItemEntry, values: StatusValues) -> NSImage {
        let metric = entry.metric
        let config = entry.config
        let metrics = Metrics(scale: CGFloat(config.size.scale))

        var parts: [Part] = []
        if config.showsLabel {
            parts.append(label(metric.shortLabel, metrics: metrics))
        }
        if let visual = visualization(for: metric, config: config, values: values, metrics: metrics) {
            parts.append(visual)
        }
        if config.showsNumber {
            parts.append(number(for: metric, config: config, values: values, metrics: metrics))
        }

        let leading = CGFloat(config.leadingMargin)
        let trailing = CGFloat(config.trailingMargin)
        let spacing = metrics.spacing
        let content = parts.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(parts.count - 1, 0))
        let drawnParts = parts

        let image = NSImage(size: NSSize(width: max(1, ceil(leading + content + trailing)), height: height),
                            flipped: false) { rect in
            var x = rect.minX + leading
            for part in drawnParts {
                part.draw(NSRect(x: x, y: rect.minY, width: part.width, height: rect.height))
                x += part.width + spacing
            }
            return true
        }
        image.cacheMode = .never
        image.isTemplate = false
        return image
    }

    // MARK: - Sizes

    private struct Metrics: Sendable {
        let scale: CGFloat
        var labelSize: CGFloat { (10 * scale).rounded() }
        var numberSize: CGFloat { (12 * scale).rounded() }
        var gauge: CGFloat { min(20, (15 * scale).rounded()) }
        var graphWidth: CGFloat { (34 * scale).rounded() }
        var spacing: CGFloat { (4 * scale).rounded() }
        /// Vertical inset of bars and graphs; larger items use more of the bar's height.
        var inset: CGFloat { max(2, (4 / scale).rounded()) }
    }

    private struct Part: Sendable {
        let width: CGFloat
        let draw: @Sendable (NSRect) -> Void
    }

    // MARK: - Label and number

    private static func label(_ text: String, metrics: Metrics) -> Part {
        let size = metrics.labelSize
        return Part(width: Text.width(text, size: size, weight: .semibold)) { rect in
            Text.draw(text, size: size, weight: .semibold, color: .secondaryLabelColor, in: rect)
        }
    }

    private static func number(for metric: StatusMetric, config: StatusItemConfig, values: StatusValues,
                               metrics: Metrics) -> Part {
        let color = config.numberColor.flatMap(NSColor.init(hexString:)) ?? .labelColor
        let size = metrics.numberSize

        switch metric.unit {
        case .rate:
            let (first, second) = metric == .network
                ? ("↓ ", "↑ ")
                : (L10n.Disk.readShort + " ", L10n.Disk.writeShort + " ")
            let a = first + Formatters.compactRate(values.primary ?? 0)
            let b = second + Formatters.compactRate(values.secondary ?? 0)
            let slot = max(Text.width(first + Formatters.widestCompactRate, size: size, weight: .regular),
                           Text.width(second + Formatters.widestCompactRate, size: size, weight: .regular))
            let gap = metrics.spacing
            return Part(width: slot * 2 + gap) { rect in
                Text.draw(a, size: size, weight: .regular, color: color, alignment: .right,
                          in: NSRect(x: rect.minX, y: rect.minY, width: slot, height: rect.height))
                Text.draw(b, size: size, weight: .regular, color: color, alignment: .right,
                          in: NSRect(x: rect.minX + slot + gap, y: rect.minY, width: slot, height: rect.height))
            }
        case .fraction:
            let value = values.primary.map(Formatters.percent) ?? "–"
            return Part(width: Text.width(Formatters.percent(1), size: size, weight: .regular)) { rect in
                Text.draw(value, size: size, weight: .regular, color: color, alignment: .right, in: rect)
            }
        case .celsius:
            let value = values.primary.map { L10n.StatusItem.celsius(Int($0.rounded())) } ?? "–"
            return Part(width: Text.width(L10n.StatusItem.celsius(100), size: size, weight: .regular)) { rect in
                Text.draw(value, size: size, weight: .regular, color: color, alignment: .right, in: rect)
            }
        }
    }

    // MARK: - Visualizations

    private static func visualization(for metric: StatusMetric, config: StatusItemConfig, values: StatusValues,
                                      metrics: Metrics) -> Part? {
        let warning = values.exceedsThreshold(config)
        let custom = config.visualizationColor.flatMap(NSColor.init(hexString:))
        let override = warning ? NSColor(hexString: config.thresholdColor) ?? .systemRed : custom
        let color = override ?? PaletteColor.color(for: metric)
        let fraction = values.fraction(for: metric)

        switch config.resolvedVisualization(for: metric) {
        case .none:
            return nil
        case .ring:
            return ring(fraction: fraction, color: color, metrics: metrics)
        case .pie:
            let wedges = override.map { [(fraction, $0)] } ?? defaultWedges(for: metric, values)
            return pie(wedges, metrics: metrics)
        case .bars:
            return metric == .cpu
                ? historyBars(Array(values.history.suffix(StatusValues.historyBars)), color: color, metrics: metrics)
                : meter(fraction: fraction, color: color, metrics: metrics)
        case .graph:
            switch metric.unit {
            case .rate:
                let peak = (values.history + values.secondaryHistory).max() ?? 0
                return graph([(values.history, color), (values.secondaryHistory, PaletteColor.secondary(for: metric))],
                             range: 0...(peak > 0 ? peak * 1.15 : 1), metrics: metrics)
            case .fraction:
                return graph([(values.history, color)], range: 0...1, metrics: metrics)
            case .celsius:
                // Scale to the recent range so small changes stay visible.
                let low = (values.history.min() ?? 30) - 3
                let high = max((values.history.max() ?? 60) + 3, low + 10)
                return graph([(values.history, color)], range: low...high, metrics: metrics)
            }
        }
    }

    private static func ring(fraction: Double, color: NSColor, metrics: Metrics) -> Part {
        let diameter = metrics.gauge
        return Part(width: diameter) { rect in
            let lineWidth = max(2, diameter / 6)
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

    private static func pie(_ wedges: [(Double, NSColor)], metrics: Metrics) -> Part {
        let diameter = metrics.gauge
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

    private static func historyBars(_ history: [Double], color: NSColor, metrics: Metrics) -> Part {
        let barWidth = 2.5 * metrics.scale
        let gap: CGFloat = 1
        let count = StatusValues.historyBars
        let inset = metrics.inset - 1
        return Part(width: (CGFloat(count) * (barWidth + gap) - gap).rounded(.up)) { rect in
            let area = rect.insetBy(dx: 0, dy: inset)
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

    private static func meter(fraction: Double, color: NSColor, metrics: Metrics) -> Part {
        let inset = metrics.inset - 1
        return Part(width: (4 * metrics.scale).rounded()) { rect in
            let track = rect.insetBy(dx: 0, dy: inset)
            NSColor.quaternaryLabelColor.setFill()
            NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
            color.setFill()
            let filled = NSRect(x: track.minX, y: track.minY, width: track.width, height: track.height * fraction)
            NSBezierPath(roundedRect: filled, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }

    /// Line graphs that fill in from the right as history grows, over a faint baseline.
    private static func graph(_ series: [([Double], NSColor)], range: ClosedRange<Double>, metrics: Metrics) -> Part {
        let inset = metrics.inset
        return Part(width: metrics.graphWidth) { rect in
            let area = rect.insetBy(dx: 0, dy: inset)
            NSColor.quaternaryLabelColor.setFill()
            NSRect(x: area.minX, y: area.minY, width: area.width, height: 1).fill()

            let span = max(range.upperBound - range.lowerBound, .ulpOfOne)
            let slots = CGFloat(StatusValues.graphSamples - 1)
            for (values, color) in series where values.count > 1 {
                let offset = CGFloat(StatusValues.graphSamples - values.count)
                let path = NSBezierPath()
                for (index, value) in values.enumerated() {
                    let x = area.minX + (CGFloat(index) + offset) / slots * area.width
                    let y = area.minY + CGFloat(min(max((value - range.lowerBound) / span, 0), 1)) * area.height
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
    private static func defaultWedges(for metric: StatusMetric, _ values: StatusValues) -> [(Double, NSColor)] {
        let colors: [NSColor] = switch metric {
        case .cpu: [PaletteColor.cpu, PaletteColor.cpuSystem]
        case .memory: [PaletteColor.memory, PaletteColor.memoryWired, PaletteColor.memoryCompressed]
        default: [PaletteColor.color(for: metric)]
        }
        return Array(zip(values.parts, colors))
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
    /// Main color of a metric.
    public static func color(for metric: StatusMetric) -> NSColor {
        switch metric {
        case .cpu: cpu
        case .memory: memory
        case .network: download
        case .diskActivity, .diskSpace: disk
        case .chipTemperature, .ssdTemperature, .batteryTemperature: temperature
        }
    }

    /// Color of the second series of a rate metric (upload, write).
    public static func secondary(for metric: StatusMetric) -> NSColor {
        metric == .network ? upload : diskWrite
    }
}
