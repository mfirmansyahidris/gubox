import AppKit
import LookoutCore
import LookoutKit

/// Mini dashboard shown when the menu bar item is clicked, built with AppKit so the
/// helper never loads SwiftUI. One custom view draws the tiles; the footer uses buttons.
@MainActor
final class StatusPanelController: NSViewController {
    private let monitor: SystemMonitor
    private let openDashboard: (_ section: String?) -> Void
    private let quit: () -> Void
    private let tiles = PanelTilesView()

    init(monitor: SystemMonitor,
         openDashboard: @escaping (_ section: String?) -> Void,
         quit: @escaping () -> Void) {
        self.monitor = monitor
        self.openDashboard = openDashboard
        self.quit = quit
        super.init(nibName: nil, bundle: nil)
    }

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

        let stack = NSStackView(views: [tiles, divider, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        for view in [tiles, divider, footer] {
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
            self.tiles.model = PanelModel(monitor: self.monitor)
        }
    }

    @objc private func openTapped() { openDashboard(nil) }
    @objc private func settingsTapped() { openDashboard("settings") }
    @objc private func quitTapped() { quit() }
}

/// Values the panel draws, copied from the monitor.
struct PanelModel: Equatable {
    var chip = ""
    var cpu = 0.0
    var cpuHistory: [Double] = []
    var memory: Double?
    var memoryHistory: [Double] = []
    var download = 0.0
    var upload = 0.0
    var downloadHistory: [Double] = []
    var uploadHistory: [Double] = []
    var diskFree: UInt64?
    var diskUsed: Double?

    init() {}

    @MainActor
    init(monitor: SystemMonitor) {
        chip = monitor.info.chip
        cpu = monitor.cpu.total
        cpuHistory = monitor.cpuHistory.values
        memory = monitor.memory?.usedFraction
        memoryHistory = monitor.memoryHistory.values
        download = monitor.network.downloadPerSecond
        upload = monitor.network.uploadPerSecond
        downloadHistory = monitor.downloadHistory.values
        uploadHistory = monitor.uploadHistory.values
        diskFree = monitor.disk?.availableCapacity
        diskUsed = monitor.disk?.usedFraction
    }
}

/// Header and the 2×2 grid of metric tiles, drawn directly.
final class PanelTilesView: NSView {
    static let width: CGFloat = 312
    private static let headerHeight: CGFloat = 18
    private static let tileHeight: CGFloat = 76
    private static let gap: CGFloat = 8

    var model = PanelModel() {
        didSet { if model != oldValue { needsDisplay = true } }
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.width, height: Self.headerHeight + 12 + Self.tileHeight * 2 + Self.gap)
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

        drawTile(tile(0, 0), title: L10n.Metric.cpu, value: Formatters.percent(model.cpu)) { rect in
            drawLine(model.cpuHistory, maximum: 1, color: PaletteColor.cpu, in: rect)
        }
        drawTile(tile(1, 0), title: L10n.Metric.memory,
                 value: model.memory.map(Formatters.percent) ?? "–") { rect in
            drawLine(model.memoryHistory, maximum: 1, color: PaletteColor.memory, in: rect)
        }
        drawTile(tile(0, 1), title: L10n.Metric.network,
                 value: "↓ " + Formatters.compactRate(model.download),
                 caption: "↑ " + Formatters.compactRate(model.upload)) { rect in
            let peak = (model.downloadHistory + model.uploadHistory).max() ?? 0
            let maximum = peak > 0 ? peak * 1.15 : 1
            drawLine(model.downloadHistory, maximum: maximum, color: PaletteColor.download, in: rect)
            drawLine(model.uploadHistory, maximum: maximum, color: PaletteColor.upload, in: rect)
        }
        drawTile(tile(1, 1), title: L10n.Metric.disk,
                 value: model.diskFree.map { L10n.Disk.free(Formatters.storage($0)) } ?? "–",
                 caption: model.diskUsed.map(Formatters.percent)) { rect in
            drawMeter(model.diskUsed ?? 0, color: PaletteColor.disk, in: rect)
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

    /// Line graph that fills in from the right, over a faint baseline.
    private func drawLine(_ values: [Double], maximum: Double, color: NSColor, in rect: NSRect) {
        NSColor.quaternaryLabelColor.setFill()
        NSRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1).fill()
        guard values.count > 1 else { return }

        let slots = CGFloat(SystemMonitor.historyLength - 1)
        let offset = CGFloat(SystemMonitor.historyLength - values.count)
        let path = NSBezierPath()
        for (index, value) in values.enumerated() {
            let x = rect.minX + (CGFloat(index) + offset) / slots * rect.width
            let y = rect.maxY - CGFloat(min(max(value / maximum, 0), 1)) * rect.height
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
