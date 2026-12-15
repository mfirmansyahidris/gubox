import AppKit
import SwiftUI

/// Creates the dashboard window on demand and destroys it when closed, so a
/// menu-bar-only session does not keep the dashboard's views and buffers in memory.
/// The Dock icon is shown only while the window exists.
@MainActor
final class DashboardWindowController: NSObject, NSWindowDelegate {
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

        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        // Release after AppKit finishes closing, then leave the Dock.
        Task { @MainActor in
            self.window?.contentViewController = nil
            self.window = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func makeWindow() -> NSWindow {
        let root = RootView()
            .environment(environment.settings)
            .environment(environment.monitor)
            .environment(environment.navigator)
            .frame(minWidth: 760, minHeight: 520)

        let controller = NSHostingController(rootView: root)
        controller.sceneBridgingOptions = [.toolbars, .title]

        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = L10n.App.name
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 1000, height: 680))
        if !window.setFrameUsingName(Self.frameName) {
            window.center()
        }
        window.setFrameAutosaveName(Self.frameName)
        return window
    }

    private static let frameName = "Dashboard"
}
