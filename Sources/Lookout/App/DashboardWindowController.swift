import AppKit
import LookoutKit
import SwiftUI

/// Creates the dashboard window. Closing it quits the dashboard process, which is
/// how its SwiftUI views and buffers leave memory.
@MainActor
final class DashboardWindowController: NSObject {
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
            .environment(environment.navigator)
            .environment(environment.features)
            .environment(environment.updates)
            .frame(minWidth: 760, minHeight: 520)

        let controller = NSHostingController(rootView: root)
        controller.sceneBridgingOptions = [.toolbars, .title]

        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = L10n.App.name
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 1000, height: 680))
        if !window.setFrameUsingName(Self.frameName) {
            window.center()
        }
        window.setFrameAutosaveName(Self.frameName)
        return window
    }

    private static let frameName = "Dashboard"
}
