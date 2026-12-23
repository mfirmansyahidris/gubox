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

    /// guBOX's own icon, used when no item is shown: the toolbox of `Support/Logo/gubox-icon.svg`
    /// in one colour, with the lid and latch cut out.
    public static var icon: NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
            NSColor.black.set()
            let handle = NSBezierPath(roundedRect: NSRect(x: 6, y: 1, width: 6, height: 7), xRadius: 2, yRadius: 2)
            handle.lineWidth = 1.6
            handle.stroke()
            NSBezierPath(roundedRect: NSRect(x: 0.5, y: 4, width: 17, height: 11.5), xRadius: 2, yRadius: 2).fill()
            NSGraphicsContext.current?.compositingOperation = .clear
            NSRect(x: 0, y: 8.5, width: 18, height: 1).fill(using: .clear)
            NSBezierPath(roundedRect: NSRect(x: 6.5, y: 8, width: 5, height: 3.5), xRadius: 1, yRadius: 1).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = L10n.App.name
        return image
    }

    public static func image(for entry: StatusItemEntry, values: StatusValues) -> NSImage {
        let metric = entry.metric
        let config = entry.config
        let metrics = Metrics(scale: CGFloat(config.size.scale), textSize: config.textSize.map { CGFloat($0) },
                              spacing: CGFloat(config.partSpacing))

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

    /// Every metric in one image, `gap` points apart. Also returns where each metric
    /// sits, so hover can tell which one the pointer is over.
    public static func groupImage(for items: [(entry: StatusItemEntry, values: StatusValues)],
                                  gap: CGFloat) -> (image: NSImage, segments: [(metric: StatusMetric, span: ClosedRange<CGFloat>)]) {
        let images = items.map { image(for: $0.entry, values: $0.values) }
        var segments: [(metric: StatusMetric, span: ClosedRange<CGFloat>)] = []
        var x: CGFloat = 0
        for (item, part) in zip(items, images) {
            segments.append((item.entry.metric, x...(x + part.size.width)))
            x += part.size.width + gap
        }
        let width = max(1, x - (images.isEmpty ? 0 : gap))
        let origins = segments.map(\.span.lowerBound)
        let group = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { rect in
            for (part, origin) in zip(images, origins) {
                part.draw(in: NSRect(x: rect.minX + origin, y: rect.minY, width: part.size.width, height: part.size.height))
            }
            return true
        }
        group.cacheMode = .never
        group.isTemplate = false
        return (group, segments)
    }

    // MARK: - Sizes

    private struct Metrics: Sendable {
        let scale: CGFloat
        /// The user's text size, when set; otherwise text follows `scale`.
        let textSize: CGFloat?
        /// Space between the label, the visualization and the number, as the user set it.
        let spacing: CGFloat
        var labelSize: CGFloat { textSize.map { max(8, $0 - 2) } ?? (10 * scale).rounded() }
        var numberSize: CGFloat { textSize ?? (12 * scale).rounded() }
        /// Two lines stacked in the bar's height.
        var stackedSize: CGFloat {
            min(CGFloat(StatusItemConfig.stackedTextSizeLimit), textSize ?? (9 * scale).rounded())
        }
        var gauge: CGFloat { min(20, (15 * scale).rounded()) }
        var graphWidth: CGFloat { (34 * scale).rounded() }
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
            // Two values stacked to save width: upload (or write) above, download (or read) below.
            // Network draws its arrows as shapes: the arrow glyphs sit lower than the digits.
            let small = metrics.stackedSize
            let top = Formatters.compactRate(values.secondary ?? 0)
            let bottom = Formatters.compactRate(values.primary ?? 0)
            let prefix: (up: String, down: String)? = metric == .network
                ? nil
                : (L10n.Disk.writeShort + " ", L10n.Disk.readShort + " ")
            let marker = prefix.map { max(Text.width($0.up, size: small, weight: .regular),
                                          Text.width($0.down, size: small, weight: .regular)) }
                ?? (small * 0.6).rounded() + 3
            let digits = Text.width(Formatters.widestCompactRate, size: small, weight: .regular)
            return Part(width: marker + digits) { rect in
                let half = rect.height / 2
                let rows = [(NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: half), top, true),
                            (NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: half), bottom, false)]
                for (row, value, isUp) in rows {
                    // Left-aligned next to the marker; the part keeps the widest value's width.
                    Text.draw(value, size: small, weight: .regular, color: color,
                              in: NSRect(x: row.minX + marker, y: row.minY, width: digits, height: row.height))
                    let markerRect = NSRect(x: row.minX, y: row.minY, width: marker, height: row.height)
                    if let prefix {
                        Text.draw(isUp ? prefix.up : prefix.down, size: small, weight: .regular, color: color, in: markerRect)
                    } else {
                        drawArrow(up: isUp, size: small, color: color,
                                  centerY: Text.digitCenter(size: small, in: row), x: markerRect.minX)
                    }
                }
            }
        case .fraction:
            let value = values.primary.map(Formatters.percent) ?? "–"
            // Left-aligned so the number sits right next to the label or visualization; the part
            // keeps the widest value's width so neighbouring items do not move.
            return Part(width: Text.width(Formatters.percent(1), size: size, weight: .regular)) { rect in
                Text.draw(value, size: size, weight: .regular, color: color, in: rect)
            }
        case .celsius:
            let value = values.primary.map { L10n.StatusItem.temperature($0) } ?? "–"
            return Part(width: Text.width(L10n.StatusItem.temperature(100), size: size, weight: .regular)) { rect in
                Text.draw(value, size: size, weight: .regular, color: color, in: rect)
            }
        }
    }

    /// A thin arrow as tall as the digits, centred on them.
    nonisolated private static func drawArrow(up: Bool, size: CGFloat, color: NSColor, centerY: CGFloat, x: CGFloat) {
        let height = (size * 0.72).rounded()
        let width = (size * 0.6).rounded()
        let midX = x + width / 2
        let tip = up ? centerY + height / 2 : centerY - height / 2
        let tail = up ? centerY - height / 2 : centerY + height / 2
        let head = up ? tip - width / 2 : tip + width / 2
        let path = NSBezierPath()
        path.move(to: NSPoint(x: midX, y: tail))
        path.line(to: NSPoint(x: midX, y: tip))
        path.move(to: NSPoint(x: x + 0.5, y: head))
        path.line(to: NSPoint(x: midX, y: tip))
        path.line(to: NSPoint(x: x + width - 0.5, y: head))
        path.lineWidth = max(1, size / 9)
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }

    // MARK: - Visualizations

    private static func visualization(for metric: StatusMetric, config: StatusItemConfig, values: StatusValues,
                                      metrics: Metrics) -> Part? {
        let warning = values.exceedsThreshold(config)
        let hot = NSColor(hexString: config.thresholdColor) ?? .systemRed
        let heat = metric.unit == .celsius && config.followsTemperature
            ? values.primary.map { PaletteColor.heat(celsius: $0, threshold: config.threshold, hot: hot) }
            : nil
        let custom = heat ?? config.visualizationColor.flatMap(NSColor.init(hexString:))
        let override = warning ? hot : custom
        let color = override ?? PaletteColor.color(for: metric)
        let fraction = values.fraction(for: metric)
        let secondary = config.secondaryColor.flatMap(NSColor.init(hexString:)) ?? PaletteColor.secondary(for: metric)

        switch config.resolvedVisualization(for: metric) {
        case .none:
            return nil
        case .ring where metric.unit == .rate:
            // Right half: download or read. Left half: upload or write.
            return splitRing(right: fraction, rightColor: color,
                             left: values.secondaryFraction, leftColor: secondary,
                             metrics: metrics)
        case .ring where metric == .memory:
            // Memory in use and swap both from the top (a full turn of swap is the limit); where
            // they overlap the ring takes a third color. Above the limit, swap turns the warning
            // color and "!" sits in the middle.
            let swap = SwapStyle(config: config, values: values)
            return overlapRing(first: fraction, firstColor: color, second: swap.fraction,
                               secondColor: swap.color, overlapColor: swap.overlap,
                               alert: swap.alert, metrics: metrics)
        case .pie where metric == .memory:
            // The pie stays memory; a thin line around it shows swap, a whole red circle above the limit.
            let wedges = override.map { [(fraction, $0)] } ?? defaultWedges(for: metric, values)
            let swap = SwapStyle(config: config, values: values)
            return pie(wedges, rim: (swap.alert == nil ? swap.fraction : 1, swap.alert ?? swap.color), metrics: metrics)
        case .bars where metric == .memory:
            let swap = SwapStyle(config: config, values: values)
            return overlapMeter(first: fraction, firstColor: color, second: swap.fraction, secondColor: swap.color,
                                overlapColor: swap.overlap, alert: swap.alert, metrics: metrics)
        case .graph where metric == .memory:
            let swap = SwapStyle(config: config, values: values)
            return overlapGraph(first: values.history, firstColor: color,
                                second: values.swapHistory(limit: config.swapLimit), secondColor: swap.alert ?? swap.color,
                                overlapColor: swap.overlap, alert: swap.alert, metrics: metrics)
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
                return graph([(values.history, color), (values.secondaryHistory, secondary)],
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

    /// Two half rings growing down from the top: `right` clockwise, `left` counterclockwise.
    private static func splitRing(right: Double, rightColor: NSColor, left: Double, leftColor: NSColor,
                                  metrics: Metrics) -> Part {
        let diameter = metrics.gauge
        return Part(width: diameter) { rect in
            let lineWidth = max(2, diameter / 6)
            let circle = NSRect(x: rect.minX, y: rect.midY - diameter / 2, width: diameter, height: diameter)
                .insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            let center = NSPoint(x: circle.midX, y: circle.midY)
            let track = NSBezierPath(ovalIn: circle)
            track.lineWidth = lineWidth
            NSColor.tertiaryLabelColor.setStroke()
            track.stroke()

            for (share, color, clockwise) in [(right, rightColor, true), (left, leftColor, false)] where share > 0.005 {
                let sweep = CGFloat(share) * 180
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: circle.width / 2, startAngle: 90,
                              endAngle: clockwise ? 90 - sweep : 90 + sweep, clockwise: clockwise)
                arc.lineWidth = lineWidth
                arc.lineCapStyle = .round
                color.setStroke()
                arc.stroke()
            }
        }
    }

    /// One ring with two arcs from the top. Where both reach, the ring takes `overlapColor`;
    /// past that it takes the color of the longer arc. With `alert`, `second` counts as a full
    /// turn in that color and "!" sits in the middle.
    private static func overlapRing(first: Double, firstColor: NSColor, second: Double, secondColor: NSColor,
                                    overlapColor: NSColor, alert: NSColor?, metrics: Metrics) -> Part {
        let diameter = metrics.gauge
        let memory = min(max(first, 0), 1)
        let swap = alert == nil ? min(max(second, 0), 1) : 1
        // The longer arc is drawn first, then the shared part over it from the same start.
        let longer = max(memory, swap)
        let shared = min(memory, swap)
        let longerColor: NSColor = swap > memory ? (alert ?? secondColor) : firstColor
        let markColor: NSColor? = alert
        return Part(width: diameter) { rect in
            let lineWidth = max(2, diameter / 6)
            let circle = NSRect(x: rect.minX, y: rect.midY - diameter / 2, width: diameter, height: diameter)
                .insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            strokeArc(1, in: circle, lineWidth: lineWidth, color: .tertiaryLabelColor)
            strokeArc(longer, in: circle, lineWidth: lineWidth, color: longerColor)
            strokeArc(shared, in: circle, lineWidth: lineWidth, color: overlapColor)
            if let markColor {
                let hole = circle.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
                Text.draw("!", size: max(8, (hole.height * 1.1).rounded()), weight: .heavy, color: markColor,
                          alignment: .center, in: hole.insetBy(dx: -3, dy: -3))
            }
        }
    }

    /// An arc from the top, clockwise, covering `share` of `circle`.
    nonisolated private static func strokeArc(_ share: Double, in circle: NSRect, lineWidth: CGFloat, color: NSColor) {
        guard share > 0.005 else { return }
        let path = NSBezierPath()
        if share >= 1 {
            path.appendOval(in: circle)
        } else {
            path.appendArc(withCenter: NSPoint(x: circle.midX, y: circle.midY), radius: circle.width / 2,
                           startAngle: 90, endAngle: 90 - CGFloat(share) * 360, clockwise: true)
            path.lineCapStyle = .round
        }
        path.lineWidth = lineWidth
        color.setStroke()
        path.stroke()
    }

    /// Swap colors and level for a memory item.
    private struct SwapStyle {
        let fraction: Double
        let color: NSColor
        let overlap: NSColor
        /// The warning color when swap is above the limit.
        let alert: NSColor?

        init(config: StatusItemConfig, values: StatusValues) {
            let swap = values.swap(limit: config.swapLimit)
            fraction = swap.fraction
            color = config.swapColor.flatMap(NSColor.init(hexString:)) ?? PaletteColor.swap
            overlap = config.swapOverlapColor.flatMap(NSColor.init(hexString:)) ?? PaletteColor.memorySwapOverlap
            alert = swap.exceeds ? NSColor(hexString: config.thresholdColor) ?? .systemRed : nil
        }
    }

    /// Width of the "!" drawn beside a bar or graph when swap is above the limit.
    nonisolated private static func markWidth(_ metrics: Metrics) -> CGFloat { (6 * metrics.scale).rounded() }

    nonisolated private static func drawMark(_ color: NSColor, metrics: Metrics, in rect: NSRect) {
        Text.draw("!", size: (13 * metrics.scale).rounded(), weight: .heavy, color: color, alignment: .center, in: rect)
    }

    /// A vertical bar with two fills from the bottom; where both reach it takes `overlapColor`.
    /// With `alert`, `second` fills the whole bar in that color and "!" follows the bar.
    private static func overlapMeter(first: Double, firstColor: NSColor, second: Double, secondColor: NSColor,
                                     overlapColor: NSColor, alert: NSColor?, metrics: Metrics) -> Part {
        let inset = metrics.inset - 1
        let barWidth = (4 * metrics.scale).rounded()
        let memory = min(max(first, 0), 1)
        let swap = alert == nil ? min(max(second, 0), 1) : 1
        let longer = max(memory, swap)
        let shared = min(memory, swap)
        let longerColor: NSColor = swap > memory ? (alert ?? secondColor) : firstColor
        let markColor: NSColor? = alert
        let extra = alert == nil ? 0 : markWidth(metrics) + 1
        return Part(width: barWidth + extra) { rect in
            let track = NSRect(x: rect.minX, y: rect.minY, width: barWidth, height: rect.height).insetBy(dx: 0, dy: inset)
            NSColor.quaternaryLabelColor.setFill()
            NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
            for (share, color) in [(longer, longerColor), (shared, overlapColor)] where share > 0 {
                color.setFill()
                let filled = NSRect(x: track.minX, y: track.minY, width: track.width, height: track.height * share)
                NSBezierPath(roundedRect: filled, xRadius: 1.5, yRadius: 1.5).fill()
            }
            if let markColor {
                drawMark(markColor, metrics: metrics,
                         in: NSRect(x: track.maxX + 1, y: rect.minY, width: rect.maxX - track.maxX - 1, height: rect.height))
            }
        }
    }

    /// Two filled areas from the bottom on a 0...1 scale; where both reach the graph takes
    /// `overlapColor`. With `alert`, "!" follows the graph.
    private static func overlapGraph(first: [Double], firstColor: NSColor, second: [Double], secondColor: NSColor,
                                     overlapColor: NSColor, alert: NSColor?, metrics: Metrics) -> Part {
        let inset = metrics.inset
        let graphWidth = metrics.graphWidth
        let count = min(first.count, second.count)
        let memory = Array(first.suffix(count)).map { min(max($0, 0), 1) }
        let swap = Array(second.suffix(count)).map { min(max($0, 0), 1) }
        let shared = zip(memory, swap).map { min($0, $1) }
        let markColor: NSColor? = alert
        let extra = alert == nil ? 0 : markWidth(metrics) + 1
        return Part(width: graphWidth + extra) { rect in
            let area = NSRect(x: rect.minX, y: rect.minY, width: graphWidth, height: rect.height).insetBy(dx: 0, dy: inset)
            NSColor.quaternaryLabelColor.setFill()
            NSRect(x: area.minX, y: area.minY, width: area.width, height: 1).fill()
            if count > 1 {
                let slots = CGFloat(StatusValues.graphSamples - 1)
                let offset = CGFloat(StatusValues.graphSamples - count)
                for (values, color) in [(swap, secondColor), (memory, firstColor), (shared, overlapColor)] {
                    let path = NSBezierPath()
                    let startX = area.minX + offset / slots * area.width
                    path.move(to: NSPoint(x: startX, y: area.minY))
                    for (index, value) in values.enumerated() {
                        let x = area.minX + (CGFloat(index) + offset) / slots * area.width
                        path.line(to: NSPoint(x: x, y: area.minY + CGFloat(value) * area.height))
                    }
                    path.line(to: NSPoint(x: area.maxX, y: area.minY))
                    path.close()
                    color.setFill()
                    path.fill()
                }
            }
            if let markColor {
                drawMark(markColor, metrics: metrics,
                         in: NSRect(x: area.maxX + 1, y: rect.minY, width: rect.maxX - area.maxX - 1, height: rect.height))
            }
        }
    }

    /// - Parameter rim: a thin line around the pie from the top: share and color.
    private static func pie(_ wedges: [(Double, NSColor)], rim: (Double, NSColor)? = nil, metrics: Metrics) -> Part {
        let diameter = metrics.gauge
        let rimWidth: CGFloat = rim == nil ? 0 : max(1.5, (diameter / 10).rounded())
        return Part(width: diameter) { rect in
            let outer = NSRect(x: rect.minX, y: rect.midY - diameter / 2, width: diameter, height: diameter)
            if let rim {
                let line = outer.insetBy(dx: rimWidth / 2, dy: rimWidth / 2)
                strokeArc(1, in: line, lineWidth: rimWidth, color: .quaternaryLabelColor)
                strokeArc(rim.0, in: line, lineWidth: rimWidth, color: rim.1)
            }
            let circle = rim == nil ? outer : outer.insetBy(dx: rimWidth + 1, dy: rimWidth + 1)
            NSColor.tertiaryLabelColor.setFill()
            NSBezierPath(ovalIn: circle).fill()

            let center = NSPoint(x: circle.midX, y: circle.midY)
            var start: CGFloat = 90
            for (fraction, color) in wedges where fraction > 0 {
                let sweep = CGFloat(min(fraction, 1)) * 360
                let path = NSBezierPath()
                path.move(to: center)
                path.appendArc(withCenter: center, radius: circle.width / 2, startAngle: start,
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

    /// Height of the digits' middle when a line is drawn in `rect` by `draw`.
    static func digitCenter(size: CGFloat, in rect: NSRect) -> CGFloat {
        let font = font(size: size, weight: .regular)
        let textHeight = ("0" as NSString).size(withAttributes: [.font: font]).height
        let baseline = rect.midY + textHeight / 2 - font.ascender
        return baseline + font.capHeight / 2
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
