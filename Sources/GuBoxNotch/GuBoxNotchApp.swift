import AppKit
import GuBoxKit

/// Notch helper (named island in the code): a terminal and feature icons that grow out of the notch. Runs without
/// a Dock icon and without SwiftUI, and needs no permission.
@main
@MainActor
enum GuBoxNotchApp {
    static func main() {
        if let code = LidPermission.runIfAsked() ?? ScreenAccess.runIfAsked() { exit(code) }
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

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(openLink(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    /// A `gubox://alert` link. macOS starts the Notch for one, also after the user removed it.
    @objc private func openLink(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard GuBoxFeature.island.isAdded else { return NSApp.terminate(nil) }
        guard let link = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else { return }
        let sender = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value
        // The one that started the Notch comes before there is a controller.
        DispatchQueue.main.async { [weak self] in self?.controller?.showAlert(link: link, sender: sender) }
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
            GuBoxMessage.previewAlert.observe { [weak self] kind in self?.controller?.previewAlert(kind ?? "") },
            GuBoxMessage.suspiciousConnection.observe { [weak self] text in self?.controller?.showSuspicious(text ?? "") },
            GuBoxMessage.androidUnsent.observe { [weak self] text in self?.controller?.showUnsent(text ?? "") },
            GuBoxMessage.androidArrived.observe { [weak self] text in self?.controller?.showArrived(text ?? "") },
            GuBoxMessage.agentChanged.observe { [weak self] _ in self?.controller?.updateAgents() },
            GuBoxMessage.startAtLoginChanged.observe { _ in FeatureLoginItem.apply(for: .island) },
            GuBoxMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]
    }
}
