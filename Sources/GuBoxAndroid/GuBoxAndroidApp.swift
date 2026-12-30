import AppKit
import GuBoxKit
import GuBoxPhone

/// Android helper: shows a connected phone in Finder, and takes the files that its guBOX app
/// sends, or shows its screen. Runs without a Dock icon and without
/// SwiftUI, and does nothing while no phone is plugged in.
@main
@MainActor
enum GuBoxAndroidApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AndroidAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        _ = delegate
    }
}

@MainActor
final class AndroidAppDelegate: NSObject, NSApplicationDelegate {
    private let notice = UnsentNotice()
    private lazy var connection = PhoneConnection(
        showsInFinder: AndroidSettings.showsInFinder(), report: { $0.report() },
        unsent: { [weak self] name, reason, folder in
            // At once, as the helper may be quitting.
            AndroidAppDelegate.unsentLock.withLock {
                var all = AndroidUnsent.load()
                all.add(name, reason, folder: folder)
                all.save()
            }
            GuBoxMessage.androidStatusChanged.post()
            DispatchQueue.main.async { self?.notice.add(name, reason, folder: folder) }
        })
    private nonisolated static let unsentLock = NSLock()
    private let link = PhoneLink()
    private var observers: [NSObjectProtocol] = []
    private var removal: QuitWhenTrashed?
    private var quitSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        FeatureLoginItem.apply(for: .android)
        removal = QuitWhenTrashed(.android)
        observers = [
            GuBoxMessage.settingsChanged.observe { [connection] _ in
                connection.setShowsInFinder(AndroidSettings.showsInFinder())
            },
            GuBoxMessage.androidCommand.observe { [connection, link] section in
                switch section.flatMap(AndroidCommand.init(rawValue:)) {
                case .pair: link.load()
                case .outbox: link.offer()
                case let command?: connection.run(command)
                case nil: break
                }
            },
            GuBoxMessage.androidUnsentShown.observe { [notice] _ in notice.notchHasIt() },
            GuBoxMessage.startAtLoginChanged.observe { _ in FeatureLoginItem.apply(for: .android) },
            GuBoxMessage.quitAll.observe { _ in NSApp.terminate(nil) },
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main
            ) { [connection] note in
                guard let place = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                connection.wasUnmounted(place.path)
            }
        ]
        // Also when it is told to stop from outside, the phone leaves Finder first.
        signal(SIGTERM, SIG_IGN)
        quitSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        quitSignal?.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        quitSignal?.resume()
        connection.start(after: AndroidStatus.load())
        link.load()
    }

    func applicationWillTerminate(_ notification: Notification) {
        link.stop()
        connection.stop()
    }
}
