import AppKit
import LookoutKit

/// Island helper: a terminal and feature icons that grow out of the notch. Runs without
/// a Dock icon and without SwiftUI, and needs no permission.
@main
@MainActor
enum LookoutIslandApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = IslandAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        _ = delegate
    }
}

@MainActor
final class IslandAppDelegate: NSObject, NSApplicationDelegate {
    private var controller: IslandController?
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        FeatureLoginItem.apply(for: .island)
        let controller = IslandController(settings: IslandSettings.load())
        controller.start()
        self.controller = controller

        observers = [
            LookoutMessage.settingsChanged.observe { [weak self] _ in
                self?.controller?.settings = IslandSettings.load()
            },
            LookoutMessage.toggleIsland.observe { [weak self] _ in self?.controller?.toggle() },
            LookoutMessage.startAtLoginChanged.observe { _ in FeatureLoginItem.apply(for: .island) },
            LookoutMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]
    }
}
