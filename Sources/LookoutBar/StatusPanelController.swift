import AppKit
import LookoutCore
import LookoutKit

/// Mini dashboard shown when a menu bar item is clicked, built with AppKit so the
/// helper never loads SwiftUI. Several metrics show as tiles; a single metric shows
/// its details, as on the hover card. The footer uses buttons.
@MainActor
final class StatusPanelController: NSViewController {
    private let monitor: SystemMonitor
    private let metrics: [StatusMetric]
    private let openDashboard: (_ section: String?) -> Void
    private let quit: () -> Void
    private let tiles = PanelTilesView()
    private lazy var detail = HoverCardView(content: HoverContent(metric: metrics[0], monitor: monitor),
                                            width: PanelTilesView.width, padding: 0, graphHeight: 48)

    init(monitor: SystemMonitor,
         metrics: [StatusMetric],
         showsEverything: Bool,
         openDashboard: @escaping (_ section: String?) -> Void,
         quit: @escaping () -> Void) {
        self.monitor = monitor
        self.metrics = metrics.isEmpty ? StatusPanelController.fallbackMetrics : metrics
        self.showsEverything = showsEverything
        self.openDashboard = openDashboard
        self.quit = quit
        super.init(nibName: nil, bundle: nil)
    }

    /// Shown when no metric is in the menu bar (only Lookout's icon is).
    static let fallbackMetrics: [StatusMetric] = [.cpu, .memory, .network, .diskSpace]

    /// Group or icon panel: the menu bar's metrics as tiles, then every other reading as a row.
    private let showsEverything: Bool
    private var showsDetail: Bool { metrics.count == 1 && !showsEverything }


    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        let open = NSButton(title: L10n.Panel.openDashboard, target: self, action: #selector(openTapped))
        open.keyEquivalent = "\r"
        let settings = NSButton(image: NSImage(systemSymbolName: "gearshape",
                                               accessibilityDescription: L10n.Panel.settings) ?? NSImage(),
                                target: self, action: #selector(settingsTapped))
        settings.toolTip = L10n.Panel.settings
        let quit = NSButton(title: L10n.Panel.quit, target: self, action: #selector(quitTapped))
        for button in [open, settings, quit] {
            button.bezelStyle = .rounded
            button.controlSize = .small
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let footer = NSStackView(views: [open, spacer, settings, quit])
        footer.spacing = 8

        let divider = NSBox()
        divider.boxType = .separator

        let body: NSView = showsDetail ? detail : tiles
        let stack = NSStackView(views: [body, divider, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        for view in [body, divider, footer] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true
        }
        stack.widthAnchor.constraint(equalToConstant: PanelTilesView.width + 28).isActive = true
        view = stack
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Stops by itself once the panel is gone: the body then reads nothing observable.
        ObservationLoop.run { [weak self] in
            guard let self else { return }
            if self.showsDetail {
                self.detail.content = HoverContent(metric: self.metrics[0], monitor: self.monitor)
            } else {
                self.tiles.model = PanelModel(metrics: self.metrics, monitor: self.monitor,
                                              rows: self.showsEverything)
            }
        }
    }

    // Every temperature is read only while the panel is open.
    override func viewWillAppear() {
        super.viewWillAppear()
        guard showsEverything else { return }
        monitor.panelTemperatureSensors = Set(TemperatureSensor.allCases)
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        monitor.panelTemperatureSensors = []
    }

    @objc private func openTapped() { openDashboard(nil) }
    @objc private func settingsTapped() { openDashboard("settings") }
    @objc private func quitTapped() { quit() }
}

/// Values the panel draws, copied from the monitor.
struct PanelModel: Equatable {
    struct Tile: Equatable {
        var title: String
        var value: String
        var caption: String?
        var series: [HoverContent.Series] = []
        /// Drawn as a meter when the metric has no history (disk space).
        var meter: Double?
        var meterColor: NSColor = .clear
    }

    struct Row: Equatable {
        var title: String
        var value: String
    }

    var chip = ""
    var tiles: [Tile] = []
    var rows: [Row] = []

    init() {}

    @MainActor
    init(metrics: [StatusMetric], monitor: SystemMonitor, rows showsRows: Bool) {
        chip = monitor.info.chip
        tiles = metrics.map { Self.tile($0, monitor: monitor) }
        if showsRows { rows = Self.rows(excluding: Set(metrics), monitor: monitor) }
    }

    /// One line each for the metrics without a tile, then temperatures, swap, battery,
    /// thermal state and uptime.
    @MainActor
    private static func rows(excluding tiled: Set<StatusMetric>, monitor: SystemMonitor) -> [Row] {
        var rows: [Row] = []
        for metric in StatusMetric.allCases where !tiled.contains(metric) && metric.temperatureSensor == nil {
            let value: String
            switch metric {
            case .network:
                value = "↓ " + Formatters.compactRate(monitor.network.downloadPerSecond)
                    + " · ↑ " + Formatters.compactRate(monitor.network.uploadPerSecond)
            case .diskActivity:
                value = L10n.Disk.readShort + " " + Formatters.compactRate(monitor.disk?.readPerSecond ?? 0)
                    + " · " + L10n.Disk.writeShort + " " + Formatters.compactRate(monitor.disk?.writePerSecond ?? 0)
            case .diskSpace:
                value = monitor.disk.map {
                    L10n.Disk.free(Formatters.storage($0.availableCapacity)) + " · " + Formatters.percent($0.usedFraction)
                } ?? "–"
            default:
                value = HoverContent(metric: metric, monitor: monitor).value
            }
            rows.append(Row(title: metric.title, value: value))
        }

        let temperatures: [(TemperatureSensor, String)] = [(.chip, L10n.Panel.chip), (.ssd, L10n.Panel.ssd),
                                                           (.battery, L10n.Panel.battery)]
        let readings = temperatures.compactMap { sensor, name -> String? in
            guard let metric = StatusMetric.allCases.first(where: { $0.temperatureSensor == sensor }),
                  !tiled.contains(metric), let value = monitor.temperatures[sensor] else { return nil }
            return name + " " + L10n.StatusItem.celsius(Int(value.rounded()))
        }
        if !readings.isEmpty { rows.append(Row(title: L10n.Panel.temperatures, value: readings.joined(separator: " · "))) }

        if let memory = monitor.memory {
            rows.append(Row(title: L10n.Memory.swap, value: Formatters.memory(memory.swapUsed)))
        }
        if let battery = BatteryReader.read() {
            let level = Formatters.percent(battery.level)
            rows.append(Row(title: L10n.Panel.battery, value: battery.isCharging ? L10n.Panel.charging(level) : level))
        }
        rows.append(Row(title: L10n.Info.thermal, value: monitor.thermalState.title))
        rows.append(Row(title: L10n.Info.uptime, value: Formatters.duration(monitor.uptime)))
        return rows
    }

    @MainActor
    private static func tile(_ metric: StatusMetric, monitor: SystemMonitor) -> Tile {
        let content = HoverContent(metric: metric, monitor: monitor)
        var tile = Tile(title: metric.title, value: content.value, series: content.series)
        switch metric {
        case .network:
            tile.caption = "↑ " + Formatters.compactRate(monitor.network.uploadPerSecond)
        case .diskActivity:
            tile.caption = L10n.Disk.writeShort + " " + Formatters.compactRate(monitor.disk?.writePerSecond ?? 0)
        case .diskSpace:
            tile.value = monitor.disk.map { L10n.Disk.free(Formatters.storage($0.availableCapacity)) } ?? "–"
            tile.caption = monitor.disk.map { Formatters.percent($0.usedFraction) }
            tile.meter = monitor.disk?.usedFraction ?? 0
            tile.meterColor = PaletteColor.disk
        default:
            break
        }
        return tile
    }
}

/// Header and a two-column grid of metric tiles, drawn directly.
final class PanelTilesView: NSView {
    static let width: CGFloat = 312
    private static let headerHeight: CGFloat = 18
    private static let tileHeight: CGFloat = 76
    private static let gap: CGFloat = 8
    private static let rowHeight: CGFloat = 24

    var model = PanelModel() {
        didSet {
            guard model != oldValue else { return }
            needsDisplay = true
            if model.tiles.count != oldValue.tiles.count || model.rows.count != oldValue.rows.count {
                invalidateIntrinsicContentSize()
            }
        }
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        let rows = CGFloat(max(1, (model.tiles.count + 1) / 2))
        let lines = model.rows.isEmpty ? 0 : 6 + Self.rowHeight * CGFloat(model.rows.count)
        return NSSize(width: Self.width,
                      height: Self.headerHeight + 12 + Self.tileHeight * rows + Self.gap * (rows - 1) + lines)
    }

    override func draw(_ dirtyRect: NSRect) {
        let headerFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        draw(L10n.App.name, font: headerFont, color: .labelColor,
             in: NSRect(x: 0, y: 0, width: bounds.width / 2, height: Self.headerHeight))
        draw(model.chip, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, alignment: .right,
             in: NSRect(x: bounds.width / 2, y: 2, width: bounds.width / 2, height: Self.headerHeight))

        let tileWidth = (bounds.width - Self.gap) / 2
        let top = Self.headerHeight + 12
        func tile(_ column: Int, _ row: Int) -> NSRect {
            NSRect(x: CGFloat(column) * (tileWidth + Self.gap),
                   y: top + CGFloat(row) * (Self.tileHeight + Self.gap),
                   width: tileWidth, height: Self.tileHeight)
        }

        for (index, item) in model.tiles.enumerated() {
            drawTile(tile(index % 2, index / 2), title: item.title, value: item.value, caption: item.caption) { rect in
                if let meter = item.meter {
                    drawMeter(meter, color: item.meterColor, in: rect)
                } else {
                    drawSeries(item.series, in: rect)
                }
            }
        }

        let tileRows = CGFloat(max(1, (model.tiles.count + 1) / 2))
        var y = top + Self.tileHeight * tileRows + Self.gap * (tileRows - 1) + 6
        for row in model.rows {
            NSColor.separatorColor.setFill()
            NSRect(x: 2, y: y, width: bounds.width - 4, height: 0.5).fill()
            let line = NSRect(x: 2, y: y + 5, width: bounds.width - 4, height: 15)
            draw(row.title, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, in: line)
            draw(row.value, font: .monospacedDigitSystemFont(ofSize: 12, weight: .regular), color: .labelColor,
                 alignment: .right, in: line)
            y += Self.rowHeight
        }
    }

    // MARK: - Drawing

    private func drawTile(_ rect: NSRect, title: String, value: String, caption: String? = nil,
                          visual: (NSRect) -> Void) {
        Self.tileFill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()

        // Title on the left, caption on the right of the same line; value below.
        let content = rect.insetBy(dx: 10, dy: 8)
        let line = NSRect(x: content.minX, y: content.minY, width: content.width, height: 14)
        draw(title, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, in: line)
        if let caption {
            draw(caption, font: .monospacedDigitSystemFont(ofSize: 11, weight: .regular), color: .secondaryLabelColor,
                 alignment: .right, in: line)
        }
        draw(value, font: .monospacedDigitSystemFont(ofSize: 15, weight: .semibold), color: .labelColor,
             in: NSRect(x: content.minX, y: content.minY + 15, width: content.width, height: 20))

        visual(NSRect(x: content.minX, y: content.maxY - 24, width: content.width, height: 24))
    }

    /// A faint fill that works on the popover's light and dark material.
    private static let tileFill = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.07)
            : NSColor.black.withAlphaComponent(0.05)
    }

    private func draw(_ string: String, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left,
                      in rect: NSRect) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        (string as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    /// Line graphs that fill in from the right, over a faint baseline.
    private func drawSeries(_ series: [HoverContent.Series], in rect: NSRect) {
        NSColor.quaternaryLabelColor.setFill()
        NSRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1).fill()
        for line in series where line.values.count > 1 {
            drawLine(line.values, range: line.range, color: line.color, in: rect)
        }
    }

    private func drawLine(_ values: [Double], range: ClosedRange<Double>, color: NSColor, in rect: NSRect) {
        let span = max(range.upperBound - range.lowerBound, .ulpOfOne)
        let slots = CGFloat(SystemMonitor.historyLength - 1)
        let offset = CGFloat(SystemMonitor.historyLength - values.count)
        let path = NSBezierPath()
        for (index, value) in values.enumerated() {
            let x = rect.minX + (CGFloat(index) + offset) / slots * rect.width
            let y = rect.maxY - CGFloat(min(max((value - range.lowerBound) / span, 0), 1)) * rect.height
            index == 0 ? path.move(to: NSPoint(x: x, y: y)) : path.line(to: NSPoint(x: x, y: y))
        }
        path.lineWidth = 1.5
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }

    private func drawMeter(_ fraction: Double, color: NSColor, in rect: NSRect) {
        let track = NSRect(x: rect.minX, y: rect.maxY - 6, width: rect.width, height: 6)
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: track, xRadius: 3, yRadius: 3).fill()
        color.setFill()
        let filled = NSRect(x: track.minX, y: track.minY, width: track.width * CGFloat(min(max(fraction, 0), 1)),
                            height: track.height)
        NSBezierPath(roundedRect: filled, xRadius: 3, yRadius: 3).fill()
    }
}
