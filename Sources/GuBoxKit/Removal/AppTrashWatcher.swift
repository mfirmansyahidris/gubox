import Foundation

/// Tells when an app is moved to the Trash. macOS reports the move itself, so nothing is
/// polled and no permission is needed. An app that is replaced (an update, Homebrew, a new
/// copy dragged over it) is in its place again a moment later and does not count.
@MainActor
public final class AppTrashWatcher {
    /// Once each time the app goes to the Trash.
    public var onTrashed: (() -> Void)?
    /// The app is in its place: at the start, after it was replaced, or back again. It may
    /// still be being copied.
    public var onPresent: (() -> Void)?

    private let app: URL
    private let settle: TimeInterval
    /// Follows the app itself, wherever it is moved.
    private var appSource: DispatchSourceFileSystemObject?
    private var appFile: Int32 = -1
    /// Follows the app's folder, only while the app is not in it.
    private var folderSource: DispatchSourceFileSystemObject?
    private var check: DispatchWorkItem?

    /// `settle`: how long a replacement may take to appear.
    public init(app: URL, settle: TimeInterval = 1.5) {
        self.app = app
        self.settle = settle
    }

    public func start() {
        look()
    }

    public func stop() {
        check?.cancel()
        appSource?.cancel()
        appSource = nil
        folderSource?.cancel()
        folderSource = nil
    }

    /// Also while it is still being copied: its folder is there first, and what comes into
    /// it afterwards does not count as a change of the folder around it.
    private var isPresent: Bool { FileManager.default.fileExists(atPath: app.path) }

    private func look() {
        if isPresent {
            folderSource?.cancel()
            folderSource = nil
            appSource?.cancel()
            appFile = open(app.path, O_EVTONLY)
            appSource = source(for: appFile, events: [.rename, .delete])
            onPresent?()
        } else {
            let trashed = appSource != nil && isInTrash
            appSource?.cancel()
            appSource = nil
            if folderSource == nil {
                folderSource = source(for: open(app.deletingLastPathComponent().path, O_EVTONLY), events: .write)
            }
            if trashed { onTrashed?() }
        }
    }

    /// Where the followed app is now; its file descriptor moves along with it.
    private var isInTrash: Bool {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(appFile, F_GETPATH, &path) == 0 else { return false }
        let now = String(decoding: path.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        return !Set(URL(fileURLWithPath: now).pathComponents).isDisjoint(with: [".Trash", ".Trashes"])
    }

    private func source(for file: Int32, events: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        guard file >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: events, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.changed() } }
        source.setCancelHandler { close(file) }
        source.resume()
        return source
    }

    private func changed() {
        // The folder changes for every app in it; only this one's return matters.
        if appSource == nil, !isPresent { return }
        check?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.look() } }
        check = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settle, execute: work)
    }
}
