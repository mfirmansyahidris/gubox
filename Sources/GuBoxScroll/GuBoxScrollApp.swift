import AppKit
import GuBoxKit

/// Scroll helper: reverses the scroll direction per device. Runs without a Dock icon
/// and without SwiftUI. It needs Accessibility access, which macOS grants to this app
/// alone; until then it only waits and reports.
@main
@MainActor
enum GuBoxScrollApp {
    static func main() {
        LookoutImport.run()
        let app = NSApplication.shared
        let delegate = ScrollAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        _ = delegate
    }
}

@MainActor
final class ScrollAppDelegate: NSObject, NSApplicationDelegate {
    private let reverser = ScrollReverser()
    private var observers: [NSObjectProtocol] = []
    private var removal: QuitWhenTrashed?
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        FeatureLoginItem.apply(for: .scroll)
        removal = QuitWhenTrashed(.scroll)
        reverser.settings = ScrollSettings.load()
        checkPermission()

        observers = [
            GuBoxMessage.settingsChanged.observe { [weak self] _ in
                self?.reverser.settings = ScrollSettings.load()
            },
            GuBoxMessage.startAtLoginChanged.observe { _ in FeatureLoginItem.apply(for: .scroll) },
            GuBoxMessage.requestAccessibility.observe { [weak self] _ in
                _ = FeaturePermission.requestAccessibility()
                self?.checkPermission()
            },
            GuBoxMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]
    }

    /// Starts reversing once access is granted, stops if it is taken away, and reports
    /// either to the dashboard. Checks every 2 seconds while waiting for access, and
    /// every 30 seconds after that.
    private func checkPermission() {
        let trusted = AXIsProcessTrusted()
        FeaturePermission.report(trusted, for: .scroll)
        if trusted {
            reverser.start()
        } else {
            reverser.stop()
        }

        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: trusted ? 30 : 2, repeats: false) { _ in
            MainActor.assumeIsolated { [weak self] in self?.checkPermission() }
        }
        permissionTimer?.tolerance = trusted ? 10 : 0.5
    }
}
