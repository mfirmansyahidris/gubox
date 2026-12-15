import AppKit
import LookoutKit

/// Owns the menu bar item and its panel.
/// The panel's views exist only while it is open.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let settings: AppSettings
    private let monitor: SystemMonitor
    private var item: NSStatusItem?
    private var popover: NSPopover?
    private var lastRender: (metrics: [StatusMetric], configs: [StatusItemConfig], snapshot: StatusSnapshot)?

    init(settings: AppSettings, monitor: SystemMonitor) {
        self.settings = settings
        self.monitor = monitor
    }

    func install() {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePanel(_:))
        item.button?.setAccessibilityLabel(L10n.App.name)
        self.item = item

        ObservationLoop.run { [weak self] in
            self?.render()
        }
    }

    // MARK: - Rendering

    private func render() {
        let items = settings.visibleStatusItems
        let metrics = items.map(\.metric)
        let configs = items.map(\.config)
        let showsGraph = items.contains { $0.config.resolvedVisualization(for: $0.metric) == .graph }
        let snapshot = StatusSnapshot(monitor: monitor, graphs: showsGraph)

        if let lastRender, lastRender.metrics == metrics, lastRender.configs == configs, lastRender.snapshot == snapshot {
            return
        }
        lastRender = (metrics, configs, snapshot)
        item?.button?.image = StatusItemRenderer.render(items: items, snapshot: snapshot)
    }

    // MARK: - Panel

    @objc private func togglePanel(_ sender: NSStatusBarButton) {
        if let popover, popover.isShown {
            popover.performClose(sender)
            return
        }

        let panel = StatusPanelController(
            monitor: monitor,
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
    }
}
