import AppKit
import GuBoxKit

/// Notch helper (named island in the code): a terminal and feature icons that grow out of the notch. Runs without
/// a Dock icon and without SwiftUI, and needs no permission.
@main
@MainActor
enum GuBoxNotchApp {
    static func main() {
        if let code = LidPermission.runIfAsked() { exit(code) }
        LookoutImport.run()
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

    /// A recording is finished first, so that its file plays to the end.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        controller?.endRecording { NSApp.reply(toApplicationShouldTerminate: true) } == true ? .terminateLater : .terminateNow
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        FeatureLoginItem.apply(for: .island)
        let controller = IslandController(settings: IslandSettings.load())
        controller.start()
        self.controller = controller

        observers = [
            GuBoxMessage.settingsChanged.observe { [weak self] _ in
                self?.controller?.settings = IslandSettings.load()
            },
            GuBoxMessage.toggleIsland.observe { [weak self] _ in self?.controller?.toggle() },
            GuBoxMessage.previewAlert.observe { [weak self] kind in self?.controller?.previewAlert(kind ?? "") },
            GuBoxMessage.startAtLoginChanged.observe { _ in FeatureLoginItem.apply(for: .island) },
            GuBoxMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]
    }
}
