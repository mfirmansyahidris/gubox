import AppKit
import GuBoxKit
import SwiftUI

/// Creates the dashboard window. Closing it quits the dashboard process, which is
/// how its SwiftUI views and buffers leave memory.
@MainActor
final class DashboardWindowController: NSObject, NSToolbarDelegate {
    private unowned let environment: AppEnvironment
    private var window: NSWindow?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func show(section: AppSection? = nil) {
        if let section {
            environment.navigator.selection = section
        }
        let window = window ?? makeWindow()
        self.window = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func makeWindow() -> NSWindow {
        let root = RootView()
            .environment(environment.settings)
            .environment(environment.monitor)
            .environment(environment.battery)
            .environment(environment.navigator)
            .environment(environment.features)
            .environment(environment.updates)
            .environment(environment.cleaner)
            .environment(environment.network)
            .frame(minWidth: 760, minHeight: 520)

        let controller = NSHostingController(rootView: root)
        controller.sceneBridgingOptions = .title

        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = L10n.App.name
        window.isReleasedWhenClosed = false
        let toolbar = NSToolbar(identifier: "Dashboard")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.setContentSize(NSSize(width: 1000, height: 680))
        if !window.setFrameUsingName(Self.frameName) {
            window.center()
        }
        window.setFrameAutosaveName(Self.frameName)
        return window
    }

    // The system's own button that hides and shows the sidebar.
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool
    ) -> NSToolbarItem? {
        NSToolbarItem(itemIdentifier: identifier)
    }

    private static let frameName = "Dashboard"
}
