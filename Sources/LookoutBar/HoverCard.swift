import AppKit
import LookoutCore
import LookoutKit

/// What the tooltip and the hover card show for one metric.
struct HoverContent: Equatable {
    struct Series: Equatable {
        var values: [Double]
        var color: NSColor
        var range: ClosedRange<Double>
    }

    var title: String
    var value: String
    var rows: [(String, String)] = []
    var series: [Series] = []

    static func == (lhs: HoverContent, rhs: HoverContent) -> Bool {
        lhs.title == rhs.title && lhs.value == rhs.value && lhs.series == rhs.series
            && lhs.rows.map(\.0) == rhs.rows.map(\.0) && lhs.rows.map(\.1) == rhs.rows.map(\.1)
    }

    /// One line for a native tooltip.
    var tooltip: String {
        ([title + " " + value] + rows.map { "\($0.0) \($0.1)" }).joined(separator: " · ")
    }

    @MainActor
    init(metric: StatusMetric, monitor: SystemMonitor) {
        title = metric.title
        switch metric {
        case .cpu:
            let cpu = monitor.cpu
            value = Formatters.percent(cpu.total)
            rows = [(L10n.CPU.user, Formatters.percent(cpu.user)),
                    (L10n.CPU.system, Formatters.percent(cpu.system)),
                    (L10n.CPU.idle, Formatters.percent(max(0, 1 - cpu.total)))]
            series = [Series(values: monitor.cpuHistory.values, color: PaletteColor.cpu, range: 0...1)]
        case .memory:
            let memory = monitor.memory
            value = memory.map { Formatters.percent($0.usedFraction) } ?? "–"
            if let memory {
                rows = [(L10n.Memory.used, L10n.Memory.usedOfTotal(Formatters.memory(memory.used), Formatters.memory(memory.total))),
                        (L10n.Memory.app, Formatters.memory(memory.app)),
                        (L10n.Memory.wired, Formatters.memory(memory.wired)),
                        (L10n.Memory.compressed, Formatters.memory(memory.compressed)),
                        (L10n.Memory.swap, Formatters.memory(memory.swapUsed))]
            }
            series = [Series(values: monitor.memoryHistory.values, color: PaletteColor.memory, range: 0...1)]
        case .network:
            let network = monitor.network
            value = "↓ " + Formatters.compactRate(network.downloadPerSecond)
            rows = [(L10n.Network.download, Formatters.rate(network.downloadPerSecond)),
                    (L10n.Network.upload, Formatters.rate(network.uploadPerSecond))]
            series = Self.rateSeries(monitor.downloadHistory.values, PaletteColor.download,
                                     monitor.uploadHistory.values, PaletteColor.upload)
        case .diskActivity:
            let disk = monitor.disk
            value = L10n.Disk.readShort + " " + Formatters.compactRate(disk?.readPerSecond ?? 0)
            rows = [(L10n.Disk.read, Formatters.rate(disk?.readPerSecond ?? 0)),
                    (L10n.Disk.write, Formatters.rate(disk?.writePerSecond ?? 0))]
            series = Self.rateSeries(monitor.diskReadHistory.values, PaletteColor.disk,
                                     monitor.diskWriteHistory.values, PaletteColor.diskWrite)
        case .diskSpace:
            let disk = monitor.disk
            value = disk.map { Formatters.percent($0.usedFraction) } ?? "–"
            if let disk {
                rows = [(L10n.Disk.used, Formatters.storage(disk.usedCapacity)),
                        (L10n.Memory.free, Formatters.storage(disk.availableCapacity))]
            }
        case .chipTemperature, .ssdTemperature, .batteryTemperature:
            let sensor = metric.temperatureSensor ?? .chip
            value = monitor.temperatures[sensor].map { L10n.StatusItem.celsius(Int($0.rounded())) } ?? "–"
            let history = monitor.temperatureHistories[sensor]?.values ?? []
            if let low = history.min(), let high = history.max() {
                rows = [(L10n.StatusItem.minimum, L10n.StatusItem.celsius(Int(low.rounded()))),
                        (L10n.StatusItem.maximum, L10n.StatusItem.celsius(Int(high.rounded())))]
                series = [Series(values: history, color: PaletteColor.temperature,
                                 range: (low - 3)...max(high + 3, low + 10))]
            }
        }
    }

    private static func rateSeries(_ first: [Double], _ firstColor: NSColor,
                                   _ second: [Double], _ secondColor: NSColor) -> [Series] {
        let peak = (first + second).max() ?? 0
        let range = 0...(peak > 0 ? peak * 1.15 : 1)
        return [Series(values: first, color: firstColor, range: range),
                Series(values: second, color: secondColor, range: range)]
    }
}

/// Shows one small card under the metric the pointer rests on. The card's window and
/// view exist only while it is visible.
@MainActor
final class HoverCardController {
    /// True while the panel is open; the card would cover it.
    var isSuppressed = false {
        didSet { if isSuppressed { hide() } }
    }

    private var panel: NSPanel?
    private var cardView: HoverCardView?
    /// The menu bar item the card belongs to, and the metric it shows.
    private weak var owner: AnyObject?
    private var metric: StatusMetric?
    private var pendingShow: Task<Void, Never>?
    private weak var monitor: SystemMonitor?

    /// Shows the card for `metric` after a short rest, or at once when a card is
    /// already open (the pointer moved to the next metric of a group).
    /// `anchor` gives the metric's rectangle on screen.
    func scheduleShow(_ metric: StatusMetric, owner: AnyObject, anchor: @escaping () -> NSRect?) {
        guard !isSuppressed else { return }
        pendingShow?.cancel()
        if panel != nil {
            show(metric, owner: owner, anchor: anchor())
            return
        }
        pendingShow = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.show(metric, owner: owner, anchor: anchor())
        }
    }

    func hide(for owner: AnyObject) {
        guard self.owner == nil || self.owner === owner else { return }
        hide()
    }

    func hide() {
        pendingShow?.cancel()
        panel?.orderOut(nil)
        panel = nil
        cardView = nil
        owner = nil
        metric = nil
    }

    /// Called on every sample; updates the visible card, if any.
    func refresh(monitor: SystemMonitor) {
        self.monitor = monitor
        guard let metric, let cardView else { return }
        let content = HoverContent(metric: metric, monitor: monitor)
        if cardView.content != content {
            cardView.content = content
            resize()
        }
    }

    private func show(_ metric: StatusMetric, owner: AnyObject, anchor: NSRect?) {
        guard let monitor, let anchor else { return }
        hide()
        self.owner = owner
        self.metric = metric

        let view = HoverCardView(content: HoverContent(metric: metric, monitor: monitor))
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 10
        effect.layer?.masksToBounds = true
        effect.addSubview(view)

        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.ignoresMouseEvents = true
        panel.contentView = effect
        self.panel = panel
        cardView = view

        resize(anchor: anchor)
        panel.orderFrontRegardless()
    }

    private func resize(anchor: NSRect? = nil) {
        guard let panel, let cardView else { return }
        let size = cardView.fittingSize
        cardView.frame = NSRect(origin: .zero, size: size)
        let top = anchor.map { NSPoint(x: $0.midX - size.width / 2, y: $0.minY - 6) }
            ?? NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        var frame = NSRect(x: top.x, y: top.y - size.height, width: size.width, height: size.height)
        if let screen = panel.screen ?? NSScreen.main {
            frame.origin.x = min(max(frame.minX, screen.visibleFrame.minX + 4), screen.visibleFrame.maxX - size.width - 4)
        }
        panel.setFrame(frame, display: true)
    }
}

/// Draws the card: title and value, detail rows, and a graph of the last minute.
final class HoverCardView: NSView {
    private static let rowHeight: CGFloat = 17
    private let width: CGFloat
    private let padding: CGFloat
    private let graphHeight: CGFloat

    var content: HoverContent {
        didSet { if content != oldValue { needsDisplay = true; invalidateIntrinsicContentSize() } }
    }

    /// The panel reuses the card at its own width, without padding and with a taller graph.
    init(content: HoverContent, width: CGFloat = 220, padding: CGFloat = 12, graphHeight: CGFloat = 32) {
        self.content = content
        self.width = width
        self.padding = padding
        self.graphHeight = graphHeight
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override var fittingSize: NSSize {
        let graph = content.series.isEmpty ? 0 : graphHeight + 8
        return NSSize(width: width,
                      height: padding * 2 + 20 + 6 + CGFloat(content.rows.count) * Self.rowHeight + graph)
    }

    override var intrinsicContentSize: NSSize { fittingSize }

    override func draw(_ dirtyRect: NSRect) {
        let inner = bounds.insetBy(dx: padding, dy: padding)
        let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        draw(content.title, font: titleFont, color: .labelColor, in: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: 20))
        draw(content.value, font: .monospacedDigitSystemFont(ofSize: 13, weight: .semibold), color: .labelColor,
             alignment: .right, in: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: 20))

        var y = inner.minY + 26
        for (label, value) in content.rows {
            let line = NSRect(x: inner.minX, y: y, width: inner.width, height: Self.rowHeight)
            draw(label, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, in: line)
            draw(value, font: .monospacedDigitSystemFont(ofSize: 11, weight: .regular), color: .labelColor,
                 alignment: .right, in: line)
            y += Self.rowHeight
        }

        guard !content.series.isEmpty else { return }
        let area = NSRect(x: inner.minX, y: y + 8, width: inner.width, height: graphHeight)
        NSColor.quaternaryLabelColor.setFill()
        NSRect(x: area.minX, y: area.maxY - 1, width: area.width, height: 1).fill()
        let slots = CGFloat(SystemMonitor.historyLength - 1)
        for series in content.series where series.values.count > 1 {
            let span = max(series.range.upperBound - series.range.lowerBound, .ulpOfOne)
            let offset = CGFloat(SystemMonitor.historyLength - series.values.count)
            let path = NSBezierPath()
            for (index, value) in series.values.enumerated() {
                let x = area.minX + (CGFloat(index) + offset) / slots * area.width
                let y = area.maxY - CGFloat(min(max((value - series.range.lowerBound) / span, 0), 1)) * area.height
                index == 0 ? path.move(to: NSPoint(x: x, y: y)) : path.line(to: NSPoint(x: x, y: y))
            }
            path.lineWidth = 1.5
            path.lineJoinStyle = .round
            series.color.setStroke()
            path.stroke()
        }
    }

    private func draw(_ string: String, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left, in rect: NSRect) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        (string as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}
