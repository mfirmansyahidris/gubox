import AppKit
import GuBoxKit

/// Takes files from the paired phone's guBOX app into Downloads and text into the clipboard, and says so in the Notch.
/// Without a paired phone nothing runs.
@MainActor
public final class PhoneLink {
    private var pair: AndroidPair?
    private var receiver: LinkReceiver?
    private var meeting: LinkMeeting?
    private var retry: Timer?

    public init() {}

    public func load() {
        let new = AndroidPair.load().flatMap { $0.takesFiles ? $0 : nil }
        if let new, new.key == pair?.key, receiver != nil { return pair = new }
        stop()
        guard let new else { return }
        pair = new
        var events = LinkReceiver.Events()
        events.phone = { name in DispatchQueue.main.async { [weak self] in self?.said(hello: name, key: new.key) } }
        events.files = { files in DispatchQueue.main.async { [weak self] in self?.arrived(files) } }
        events.text = { text in DispatchQueue.main.async { [weak self] in self?.copy(text) } }
        do {
            let receiver = try LinkReceiver(pair: new.key, port: new.port, folder: .downloadsDirectory,
                                            name: Host.current().localizedName ?? "Mac", events: events)
            receiver.start()
            self.receiver = receiver
            meeting = LinkMeeting(AndroidPair.meeting, pair: new.key, receiver: receiver)
            meeting?.start()
        } catch {
            // Another program has the port just now, such as this helper before an update.
            retry = .scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.load() } }
        }
    }

    public func stop() {
        retry?.invalidate()
        meeting?.stop()
        receiver?.stop()
        (pair, receiver, meeting, retry) = (nil, nil, nil, nil)
    }

    private func said(hello name: String, key: Data) {
        // The file is the dashboard's: it may have changed.
        guard var saved = AndroidPair.load(), saved.key == key, saved.phone != name else { return }
        saved.phone = name
        try? saved.save()
        pair = saved
        GuBoxMessage.androidStatusChanged.post()
    }

    private func arrived(_ files: [URL]) {
        guard let last = files.last else { return }
        tell(files.count == 1 ? last.lastPathComponent : L10n.Android.arrivedMany(files.count), file: last.path)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        tell(L10n.Android.textArrived, file: "")
    }

    private func tell(_ what: String, file: String) {
        guard GuBoxProcess.isRunning(GuBoxProcess.islandID) else { return }
        GuBoxMessage.androidArrived.post(section: [what, pair?.phone ?? "Android", file].joined(separator: "\n"), to: GuBoxProcess.islandID)
    }
}
