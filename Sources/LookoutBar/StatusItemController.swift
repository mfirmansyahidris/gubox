import AppKit
import LookoutKit

/// Shows the visible metrics either grouped in one menu bar item or as one item per
/// metric, keeps separate items' order in step with Settings in both directions, and
/// opens the panel: every metric for the group, the clicked one for a separate item.
///
/// macOS remembers where each item sits as "NSStatusItem Preferred Position <name>"
/// (distance from the right edge of the screen) in this process's defaults. Items
/// are re-created with rewritten positions when Settings reorders them, and a
/// ⌘-drag in the menu bar is read back from the items' windows.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let settings: AppSettings
    private let monitor: SystemMonitor
    private var items: [StatusMetric: MetricStatusItem] = [:]
    private var group: GroupStatusItem?
    /// Visible metrics in the order their items were created (left to right).
    private var order: [StatusMetric] = []
    private var iconItem: NSStatusItem?
    private var popover: NSPopover?
    private var moveObserver: NSObjectProtocol?
    private var pendingOrderRead: Task<Void, Never>?
    private let hoverCard = HoverCardController()
    /// Called after Lookout's items were created anew, so the collapse divider can be
    /// created after them again (macOS puts later items further left).
    var onItemsCreated: (() -> Void)?

    init(settings: AppSettings, monitor: SystemMonitor) {
        self.settings = settings
        self.monitor = monitor
    }

    func install() {
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: nil, queue: .main
        ) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { self?.itemWindowMoved(window) }
        }
        ObservationLoop.run { [weak self] in
            self?.sync()
        }
    }

    // MARK: - Sync with settings

    private func sync() {
        let visible = settings.visibleStatusItems
        monitor.temperatureSensors = Set(visible.compactMap(\.metric.temperatureSensor))

        switch settings.statusItemLayout {
        case .grouped:
            if !items.isEmpty || !order.isEmpty {
                rebuild([])
            }
            if visible.isEmpty {
                group?.remove()
                group = nil
            } else {
                if group == nil {
                    group = GroupStatusItem(hoverCard: hoverCard, target: self, action: #selector(togglePanel(_:)))
                    onItemsCreated?()
                }
                group?.update(entries: visible, gap: settings.statusItemGap, monitor: monitor)
            }
            updateIcon(isEmpty: visible.isEmpty)
        case .separate:
            if let group {
                group.remove()
                self.group = nil
            }
            let newOrder = visible.map(\.metric)
            if newOrder != order {
                rebuild(newOrder)
            }
            for entry in visible {
                items[entry.metric]?.update(entry: entry, monitor: monitor)
            }
        }
        hoverCard.refresh(monitor: monitor)
    }

    private func rebuild(_ newOrder: [StatusMetric]) {
        let positions = StatusItemPositions()
        // Slots taken by Lookout items, left to right (largest distance from the right first).
        let current = items.keys.compactMap(positions.position(of:)).sorted(by: >)
        let saved = newOrder.compactMap(positions.position(of:)).sorted(by: >)
        var slots = current.count >= saved.count ? current : saved

        for item in items.values { item.remove() }
        items.removeAll()

        if slots.isEmpty {
            // First run: macOS puts each new item to the left of the previous one,
            // so create the rightmost first and let it pick the positions.
            for metric in newOrder.reversed() {
                items[metric] = makeItem(metric)
            }
        } else {
            // Reuse the occupied slots in the new order; extra items go further left.
            while slots.count < newOrder.count {
                slots.insert((slots.first ?? 0) + 1, at: 0)
            }
            for (metric, position) in zip(newOrder, slots.suffix(newOrder.count)) {
                positions.setPosition(position, of: metric)
            }
            for metric in newOrder {
                items[metric] = makeItem(metric)
            }
        }
        order = newOrder
        if !newOrder.isEmpty { onItemsCreated?() }
        updateIcon(isEmpty: newOrder.isEmpty)
    }

    private func makeItem(_ metric: StatusMetric) -> MetricStatusItem {
        MetricStatusItem(metric: metric, hoverCard: hoverCard, target: self, action: #selector(togglePanel(_:)))
    }

    /// Lookout's icon keeps the panel reachable when no item is shown.
    private func updateIcon(isEmpty: Bool) {
        if isEmpty, iconItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = "lookout.icon"
            item.button?.image = StatusItemRenderer.icon
            item.button?.target = self
            item.button?.action = #selector(togglePanel(_:))
            iconItem = item
        } else if !isEmpty, let iconItem {
            NSStatusBar.system.removeStatusItem(iconItem)
            self.iconItem = nil
        }
    }

    // MARK: - Positions for the collapse divider

    /// Lookout's own visible items as (autosave name, frame on screen).
    var ownItemFrames: [(name: String, frame: NSRect)] {
        var frames: [(String, NSRect)] = []
        if let window = group?.button?.window {
            frames.append((GroupStatusItem.autosaveName, window.frame))
        }
        for (metric, item) in items {
            if let window = item.window {
                frames.append((MetricStatusItem.autosaveName(for: metric), window.frame))
            }
        }
        if let window = iconItem?.button?.window {
            frames.append(("lookout.icon", window.frame))
        }
        return frames
    }

    // MARK: - Order from the menu bar

    /// A ⌘-drag moves an item's window; read the new order once things settle.
    private func itemWindowMoved(_ window: NSWindow?) {
        guard let window, items.values.contains(where: { $0.window === window }) else { return }
        pendingOrderRead?.cancel()
        pendingOrderRead = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.readOrderFromMenuBar()
        }
    }

    private func readOrderFromMenuBar() {
        let onScreen = items
            .compactMap { metric, item in item.window.map { (metric, $0.frame.minX) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
        guard onScreen.count == order.count, onScreen != order else { return }
        order = onScreen
        settings.setVisibleStatusOrder(onScreen)
    }

    // MARK: - Panel

    @objc private func togglePanel(_ sender: NSStatusBarButton) {
        hoverCard.hide()
        if let popover, popover.isShown {
            popover.performClose(sender)
            return
        }

        // A separate item shows its own metric; the group and the icon show its metrics as
        // tiles and everything else as rows.
        let separate = items.first(where: { $0.value.button === sender }).map { [$0.key] }
        let panel = StatusPanelController(
            monitor: monitor,
            metrics: separate ?? settings.visibleStatusItems.map(\.metric),
            showsEverything: separate == nil,
            openDashboard: { [weak self] section in self?.openDashboard(section: section) },
            quit: {
                LookoutMessage.quitAll.post()
                NSApp.terminate(nil)
            }
        )

        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = panel
        self.popover = popover
        hoverCard.isSuppressed = true
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Shows the dashboard: a message if it is already running, otherwise a launch.
    private func openDashboard(section: String?) {
        popover?.performClose(nil)

        if LookoutProcess.isRunning(LookoutProcess.dashboardID) {
            LookoutMessage.showDashboard.post(section: section)
        }
        guard let url = LookoutProcess.dashboardURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = section.map { ["--section", $0] } ?? []
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    func popoverDidClose(_ notification: Notification) {
        // Drop the panel so it costs no memory while closed.
        popover?.contentViewController = nil
        popover = nil
        hoverCard.isSuppressed = false
    }
}

/// The positions macOS stores for this process's status items.
private struct StatusItemPositions {
    private let defaults = UserDefaults.standard

    private func key(_ metric: StatusMetric) -> String {
        "NSStatusItem Preferred Position \(MetricStatusItem.autosaveName(for: metric))"
    }

    func position(of metric: StatusMetric) -> Double? {
        (defaults.object(forKey: key(metric)) as? NSNumber)?.doubleValue
    }

    func setPosition(_ position: Double, of metric: StatusMetric) {
        defaults.set(position, forKey: key(metric))
    }
}
