import AppKit
import LookoutKit

/// Every visible metric in one menu bar item. Lookout sets the gap between them, and
/// hover still works per metric: the pointer's position picks the metric.
@MainActor
final class GroupStatusItem: NSObject, NSViewToolTipOwner {
    static let autosaveName = "lookout.group"

    private let item: NSStatusItem
    private weak var hoverCard: HoverCardController?
    private var lastDrawn: (items: [StatusItemEntry], values: [StatusValues], gap: Int)?
    private var segments: [(metric: StatusMetric, span: ClosedRange<CGFloat>, hover: StatusHoverStyle)] = []
    private var monitor: SystemMonitor?
    private var trackingArea: NSTrackingArea?
    /// The metric under the pointer, while it is over the item.
    private var hovered: StatusMetric?

    init(hoverCard: HoverCardController, target: AnyObject, action: Selector) {
        self.hoverCard = hoverCard
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.autosaveName = Self.autosaveName
        item.button?.target = target
        item.button?.action = action
        item.button?.setAccessibilityLabel(L10n.App.name)
    }

    var button: NSStatusBarButton? { item.button }

    func remove() {
        hoverCard?.hide(for: self)
        NSStatusBar.system.removeStatusItem(item)
    }

    func update(entries: [StatusItemEntry], gap: Int, monitor: SystemMonitor) {
        self.monitor = monitor
        let values = entries.map { entry in
            let visual = entry.config.resolvedVisualization(for: entry.metric)
            return StatusValues(metric: entry.metric, monitor: monitor, graph: visual == .graph || visual == .bars)
        }
        guard lastDrawn?.items != entries || lastDrawn?.values != values || lastDrawn?.gap != gap else { return }
        let layoutChanged = lastDrawn?.items != entries || lastDrawn?.gap != gap
        lastDrawn = (entries, values, gap)

        let drawn = StatusItemRenderer.groupImage(for: Array(zip(entries, values)).map { ($0, $1) }, gap: CGFloat(gap))
        item.button?.image = drawn.image
        segments = zip(drawn.segments, entries).map { ($0.metric, $0.span, $1.config.hover) }
        if layoutChanged {
            updateHoverTracking()
        }
    }

    // MARK: - Hover

    /// Converts a segment's span in the image to the button's coordinates.
    private func rect(of span: ClosedRange<CGFloat>, in button: NSStatusBarButton) -> NSRect {
        let imageWidth = button.image?.size.width ?? 0
        let origin = (button.bounds.width - imageWidth) / 2
        return NSRect(x: origin + span.lowerBound, y: 0, width: span.upperBound - span.lowerBound,
                      height: button.bounds.height)
    }

    private func updateHoverTracking() {
        guard let button = item.button else { return }
        button.removeAllToolTips()
        for segment in segments where segment.hover == .tooltip {
            button.addToolTip(rect(of: segment.span, in: button), owner: self, userData: nil)
        }
        if let trackingArea {
            button.removeTrackingArea(trackingArea)
            self.trackingArea = nil
        }
        if segments.contains(where: { $0.hover == .card }) {
            let area = NSTrackingArea(rect: .zero,
                                      options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            button.addTrackingArea(area)
            trackingArea = area
        } else {
            hoverCard?.hide(for: self)
        }
    }

    private func segment(at point: NSPoint) -> (metric: StatusMetric, span: ClosedRange<CGFloat>, hover: StatusHoverStyle)? {
        guard let button = item.button else { return nil }
        return segments.first { rect(of: $0.span, in: button).contains(point) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        guard let monitor, let segment = segment(at: point) else { return "" }
        return HoverContent(metric: segment.metric, monitor: monitor).tooltip
    }

    // The tracking area sends these to its owner by their Objective-C names.
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) { pointerMoved(event) }
    @objc(mouseMoved:) func mouseMoved(with event: NSEvent) { pointerMoved(event) }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        hovered = nil
        hoverCard?.hide(for: self)
    }

    private func pointerMoved(_ event: NSEvent) {
        guard let button = item.button else { return }
        let point = button.convert(event.locationInWindow, from: nil)
        guard let segment = segment(at: point), segment.hover == .card else {
            if hovered != nil {
                hovered = nil
                hoverCard?.hide(for: self)
            }
            return
        }
        guard segment.metric != hovered else { return }
        hovered = segment.metric
        let span = segment.span
        hoverCard?.scheduleShow(segment.metric, owner: self) { [weak self] in
            guard let self, let button = self.item.button, let window = button.window else { return nil }
            return window.convertToScreen(button.convert(self.rect(of: span, in: button), to: nil))
        }
    }
}
