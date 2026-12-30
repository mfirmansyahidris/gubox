import AppKit
import GuBoxKit

/// Takes files from the paired phone's guBOX app into Downloads and text into the clipboard, and says so
/// in the Notch. Shows the phone's screen in a window, and gives the phone what is in the outbox.
/// Without a paired phone nothing runs.
@MainActor
public final class PhoneLink {
    private var pair: AndroidPair?
    private var receiver: LinkReceiver?
    private var meeting: LinkMeeting?
    private var retry: Timer?
    private var screen: (session: Data, window: ScreenWindow)?

    public init() {}

    public func load() {
        let new = AndroidPair.load()
        if let new, new.key == pair?.key, let receiver {
            receiver.setTakes(new.takesFiles)
            return pair = new
        }
        stop()
        guard let new else { return }
        pair = new
        var events = LinkReceiver.Events()
        events.phone = { name in DispatchQueue.main.async { [weak self] in self?.said(hello: name, key: new.key) } }
        events.files = { files in DispatchQueue.main.async { [weak self] in self?.arrived(files) } }
        events.text = { text in DispatchQueue.main.async { [weak self] in self?.copy(text) } }
        events.screen = { session, piece in DispatchQueue.main.async { [weak self] in self?.take(piece, of: session) } }
        events.giving = { id, percent in GuBoxMessage.androidGiving.post(section: "\(id) \(percent)") }
        events.given = { id in
            AndroidOutbox().remove(id)
            DispatchQueue.main.async { [weak self] in self?.offer() }
            GuBoxMessage.androidStatusChanged.post()
        }
        do {
            let receiver = try LinkReceiver(pair: new.key, port: new.port, folder: .downloadsDirectory,
                                            name: Host.current().localizedName ?? "Mac", events: events)
            receiver.start()
            self.receiver = receiver
            receiver.setTakes(new.takesFiles)
            offer()
            meeting = LinkMeeting(AndroidPair.meeting, pair: new.key, receiver: receiver)
            meeting?.start()
        } catch {
            // Another program has the port just now, such as this helper before an update.
            retry = .scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.load() } }
        }
    }

    public func offer() {
        let outbox = AndroidOutbox()
        receiver?.offer(outbox.items().map { .init(id: $0.id, name: $0.name, size: $0.size, isText: $0.isText, file: outbox.content($0)) })
    }

    public func stop() {
        retry?.invalidate()
        screen?.window.close()
        screen = nil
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

    private func take(_ piece: LinkScreen, of session: Data) {
        switch piece {
        case .began(let name):
            if let old = screen { receiver?.close(old.session) }
            screen?.window.close()
            screen = (session, ScreenWindow(phone: name, closed: { [weak self] in
                self?.receiver?.close(session)
                self?.screen = nil
            }, saved: { [weak self] in self?.arrived([$0]) }))
        case .ended where screen?.session == session:
            screen?.window.close()
            screen = nil
        default:
            if screen?.session == session { screen?.window.take(piece) }
        }
    }

    private func tell(_ what: String, file: String) {
        guard GuBoxProcess.isRunning(GuBoxProcess.islandID) else { return }
        GuBoxMessage.androidArrived.post(section: [what, pair?.phone ?? "Android", file].joined(separator: "\n"), to: GuBoxProcess.islandID)
    }
}
