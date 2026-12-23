import AppKit
import GuBoxKit
import SwiftUI

/// The window behind "About guBOX" in the app menu.
@MainActor
final class AboutWindowController {
    private unowned let environment: AppEnvironment
    private var window: NSWindow?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let root = AboutView()
            .environment(environment.monitor)
            .environment(environment.updates)
            .frame(width: 520, height: 640)

        let window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.styleMask = [.titled, .closable]
        window.title = L10n.About.title
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
