import AppKit
import GuBoxKit

/// Voice helper: lets only the user's voice through to guBOX Mic, a microphone that other apps
/// can choose. Runs without a Dock icon and without SwiftUI, and waits until an app listens.
@main
@MainActor
enum GuBoxVoiceApp {
    static func main() {
        if let code = VoiceDriver.runIfAsked() { exit(code) }
        let app = NSApplication.shared
        let delegate = VoiceAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        _ = delegate
    }
}

@MainActor
final class VoiceAppDelegate: NSObject, NSApplicationDelegate {
    private let controller = VoiceController()
    private var observers: [NSObjectProtocol] = []
    private var removal: QuitWhenTrashed?

    func applicationDidFinishLaunching(_ notification: Notification) {
        FeatureLoginItem.apply(for: .voice)
        removal = QuitWhenTrashed(.voice)
        controller.start()

        observers = [
            GuBoxMessage.settingsChanged.observe { [weak self] _ in self?.controller.reloadSettings() },
            GuBoxMessage.voiceCommand.observe { [weak self] command in
                command.flatMap(VoiceCommand.init(rawValue:)).map { self?.controller.perform($0) }
            },
            GuBoxMessage.startAtLoginChanged.observe { _ in FeatureLoginItem.apply(for: .voice) },
            GuBoxMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]
    }

    func applicationWillTerminate(_ notification: Notification) { controller.stop() }
}
