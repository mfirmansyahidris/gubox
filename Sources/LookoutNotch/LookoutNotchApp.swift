import AppKit
import LookoutKit

/// Notch helper (named island in the code): a terminal and feature icons that grow out of the notch. Runs without
/// a Dock icon and without SwiftUI, and needs no permission.
@main
@MainActor
enum LookoutNotchApp {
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
        IslandStore.moveOldFolder()
        let controller = IslandController(settings: IslandSettings.load())
        controller.start()
        self.controller = controller

        observers = [
            LookoutMessage.settingsChanged.observe { [weak self] _ in
                self?.controller?.settings = IslandSettings.load()
            },
            LookoutMessage.toggleIsland.observe { [weak self] _ in self?.controller?.toggle() },
            LookoutMessage.previewAlert.observe { [weak self] kind in self?.controller?.previewAlert(kind ?? "") },
            LookoutMessage.startAtLoginChanged.observe { _ in FeatureLoginItem.apply(for: .island) },
            LookoutMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]
    }
}
