import AppKit
import SwiftUI

/// Owns the menu bar item and its panel.
/// The panel's view hierarchy exists only while it is open.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private unowned let environment: AppEnvironment
    private var item: NSStatusItem?
    private var popover: NSPopover?
    private var lastRender: (metrics: [StatusMetric], configs: [StatusItemConfig], snapshot: StatusSnapshot)?

    init(environment: AppEnvironment) {
        self.environment = environment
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
        let items = environment.settings.visibleStatusItems
        let metrics = items.map(\.metric)
        let configs = items.map(\.config)
        let showsGraph = items.contains { $0.config.resolvedVisualization(for: $0.metric) == .graph }
        let snapshot = StatusSnapshot(monitor: environment.monitor, graphs: showsGraph)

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

        let panel = StatusPanelView(
            openDashboard: { [weak self] section in self?.openDashboard(section) },
            quit: { NSApp.terminate(nil) }
        )
        .environment(environment.monitor)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: panel)
        self.popover = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func openDashboard(_ section: AppSection?) {
        popover?.performClose(nil)
        environment.dashboard.show(section: section)
    }

    func popoverDidClose(_ notification: Notification) {
        // Drop the hosting controller so the panel costs no memory while closed.
        popover?.contentViewController = nil
        popover = nil
    }
}
