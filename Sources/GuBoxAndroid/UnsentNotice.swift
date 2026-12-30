import AppKit
import GuBoxKit

/// Says that files didn't reach the phone: in the Notch, or in a window when the Notch is off
/// or can't show it. Files that fail right after each other share one notice.
@MainActor
final class UnsentNotice {
    private var unsent = AndroidUnsent()
    private var wait: Timer?
    private var alert: NSAlert?

    func add(_ name: String, _ reason: AndroidUnsent.Reason, folder: String?) {
        unsent.add(name, reason, folder: folder)
        wait?.invalidate()
        wait = .scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tell() } }
    }

    /// The Notch shows it.
    func notchHasIt() {
        guard alert == nil else { return }
        wait?.invalidate()
        wait = nil
        unsent = AndroidUnsent()
    }

    private func tell() {
        guard alert == nil, GuBoxProcess.isRunning(GuBoxProcess.islandID) else { return showWindow() }
        GuBoxMessage.androidUnsent.post(section: [unsent.short, unsent.folder ?? ""].joined(separator: "\n"), to: GuBoxProcess.islandID)
        // An answer comes at once, unless the Notch is off, open or an older version.
        wait = .scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.showWindow() } }
    }

    private func showWindow() {
        wait = nil
        alert?.window.close()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = unsent.title
        alert.informativeText = unsent.detail
        if unsent.folder != nil {
            let show = alert.addButton(withTitle: L10n.Android.show)
            (show.target, show.action) = (self, #selector(self.show))
        }
        let close = alert.addButton(withTitle: L10n.Android.close)
        (close.target, close.action) = (self, #selector(self.close))
        close.keyEquivalent = "\u{1b}"
        // Not modal: the phone goes on working meanwhile.
        alert.layout()
        alert.window.level = .floating
        alert.window.isReleasedWhenClosed = false
        alert.window.center()
        alert.window.orderFrontRegardless()
        self.alert = alert
    }

    @objc private func show() {
        if let folder = unsent.folder { NSWorkspace.shared.open(URL(fileURLWithPath: folder, isDirectory: true)) }
        close()
    }

    @objc private func close() {
        alert?.window.close()
        alert = nil
        unsent = AndroidUnsent()
    }
}
