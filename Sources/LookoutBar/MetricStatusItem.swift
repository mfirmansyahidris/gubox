import AppKit
import LookoutKit

/// One metric's menu bar item: its image, its tooltip or hover card, and nothing else.
@MainActor
final class MetricStatusItem: NSObject {
    let metric: StatusMetric
    private let item: NSStatusItem
    private weak var hoverCard: HoverCardController?
    private var lastDrawn: (entry: StatusItemEntry, values: StatusValues)?
    private var hover: StatusHoverStyle = .none
    private var trackingArea: NSTrackingArea?

    nonisolated static func autosaveName(for metric: StatusMetric) -> String { "lookout.\(metric.rawValue)" }

    init(metric: StatusMetric, hoverCard: HoverCardController, target: AnyObject, action: Selector) {
        self.metric = metric
        self.hoverCard = hoverCard
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.autosaveName = Self.autosaveName(for: metric)
        item.button?.target = target
        item.button?.action = action
        item.button?.setAccessibilityLabel(metric.title)
    }

    var window: NSWindow? { item.button?.window }

    /// The item's rectangle on screen.
    var screenFrame: NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }
    var button: NSStatusBarButton? { item.button }

    func remove() {
        hoverCard?.hide(for: self)
        NSStatusBar.system.removeStatusItem(item)
    }

    func update(entry: StatusItemEntry, monitor: SystemMonitor) {
        let visual = entry.config.resolvedVisualization(for: metric)
        let values = StatusValues(metric: metric, monitor: monitor, graph: visual == .graph || visual == .bars)
        if lastDrawn?.entry != entry || lastDrawn?.values != values {
            lastDrawn = (entry, values)
            item.button?.image = StatusItemRenderer.image(for: entry, values: values)
        }
        setHover(entry.config.hover)
        if hover == .tooltip {
            let text = HoverContent(metric: metric, monitor: monitor).tooltip
            if item.button?.toolTip != text {
                item.button?.toolTip = text
            }
        }
    }

    // MARK: - Hover

    private func setHover(_ style: StatusHoverStyle) {
        guard style != hover, let button = item.button else { return }
        hover = style
        if style != .tooltip {
            button.toolTip = nil
        }
        if let trackingArea {
            button.removeTrackingArea(trackingArea)
            self.trackingArea = nil
            hoverCard?.hide(for: self)
        }
        if style == .card {
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            button.addTrackingArea(area)
            trackingArea = area
        }
    }

    // The tracking area sends `mouseEntered:` / `mouseExited:` to its owner. The owner is
    // not a responder, so the Objective-C names must be spelled out.
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        hoverCard?.scheduleShow(metric, owner: self) { [weak self] in self?.screenFrame }
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        hoverCard?.hide(for: self)
    }
}
