import AppKit
import GuBoxKit

/// A header line above a tab's content: its title on the left, level with the Back
/// button, and an optional button on the right.
@MainActor
func tabHeader(_ text: String, button: NSButton?) -> NSView {
    let row = NSStackView(views: [IslandUI.title(text), NSView()] + (button.map { [$0] } ?? []))
    row.orientation = .horizontal
    row.alignment = .centerY
    row.translatesAutoresizingMaskIntoConstraints = false
    row.heightAnchor.constraint(equalToConstant: IslandUI.titleHeight).isActive = true
    return row
}

/// Lays out an optional header over a body that fills the rest.
@MainActor
private func stacked(header: NSView?, body: NSView, in view: NSView) {
    body.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(body)
    if let header {
        view.addSubview(header)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            body.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6)
        ])
    } else {
        body.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
    }
    NSLayoutConstraint.activate([
        body.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        body.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        body.bottomAnchor.constraint(equalTo: view.bottomAnchor)
    ])
}

// MARK: - File shelf

/// One thing on the shelf. A pinned one stays: it opens with a click and can't be dragged
/// out. The rest are kept for a moment and leave once dragged somewhere else.
struct ShelfEntry: Codable, Equatable {
    var path: String
    var pinned = false

    var url: URL { URL(fileURLWithPath: path) }
}

/// Files kept for a moment, dropped on the notch or here and dragged out later, and
/// pinned apps, folders and files one click away.
@MainActor
final class ShelfContent: NSObject, IslandContent {
    let view = NSView()
    private let grid = TileGrid()
    private let empty = IslandUI.placeholder(symbol: "tray.and.arrow.down", text: L10n.Island.shelfEmpty)
    private var entries: [ShelfEntry] = ShelfContent.loadEntries()
    /// The shelf's own copies that were dragged out, waiting to go to the Trash.
    private var left = IslandStore.load("shelf-left.json", as: [String].self) ?? []
    /// New files arrived.
    var onAdd: (() -> Void)?
    /// What a dropped file becomes: a pointer to it, a copy, or the file itself.
    var mode: IslandShelfMode = .keep
    /// A recording still flying here: its place is kept, empty.
    var arriving: URL?

    /// Where copied and moved files live; the shelf owns what is in it.
    nonisolated static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(IslandStore.folderName, isDirectory: true)
            .appendingPathComponent("Shelf", isDirectory: true)
    }

    private static func owns(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/")
    }

    /// The shelf as saved. Before pins it was a list of paths, and the launcher kept its
    /// own: those come in pinned, once.
    private static func loadEntries() -> [ShelfEntry] {
        var entries = IslandStore.load("shelf.json", as: [ShelfEntry].self)
            ?? (IslandStore.load("shelf.json", as: [String].self) ?? []).map { ShelfEntry(path: $0) }
        if let launcher = IslandStore.load("launcher.json", as: [String].self) {
            let pinned = launcher.filter { path in !entries.contains { $0.path == path } }.map { ShelfEntry(path: $0, pinned: true) }
            entries = pinned + entries
            IslandStore.save(entries, as: "shelf.json")
            IslandStore.remove("launcher.json")
        }
        return entries
    }

    override init() {
        super.init()
        let clear = IslandUI.textButton(L10n.Island.clear, target: self, action: #selector(clearAll))
        stacked(header: tabHeader(L10n.Island.tabShelf, button: clear), body: grid, in: view)
        IslandUI.pin(empty, in: grid)
        grid.onDrop = { [weak self] in self?.add($0) }
        // Copies dragged out while the helper last ran; whoever took them is done by now.
        if !left.isEmpty {
            discard(left.filter { path in !entries.contains { $0.path == path } }.map { URL(fileURLWithPath: $0) })
            left = []
            IslandStore.save(left, as: "shelf-left.json")
        }
    }

    func willShow() {
        // Files moved or deleted elsewhere drop off.
        entries = entries.filter { FileManager.default.fileExists(atPath: $0.path) }
        reload()
    }

    /// Apps and folders are pinned where they are: moving an app into the shelf's folder
    /// could break it, and a folder is rarely meant to leave its place. Other files are
    /// kept, copied or moved as the shelf's mode says.
    /// `moves` false: never out of where they are.
    func add(_ new: [URL], moves: Bool = true) {
        let fresh = new.filter { url in !entries.contains { $0.url == url } }
        guard !fresh.isEmpty else { return }
        let stays = fresh.filter(Self.staysInPlace)
        let files = fresh.filter { !Self.staysInPlace($0) }
        append(stays, pinned: true)
        let mode = !moves && self.mode == .move ? .keep : self.mode
        // Files already on the shelf, and pointers, need no copying.
        if mode == .keep || files.allSatisfy(Self.owns) {
            append(files, pinned: false)
            return
        }
        guard !files.isEmpty else { return }
        Task { @MainActor [weak self] in
            let placed = await Self.place(files, mode: mode)
            self?.append(placed, pinned: false)
        }
    }

    /// The place kept for the recording that is flying here, on the screen.
    var arrivingPlace: NSRect? { arriving.flatMap { grid.reveal($0)?.pictureOnScreen } }

    /// It has landed, or won't: its tile shows.
    func arrived() {
        let tile = arriving.flatMap(grid.reveal)
        arriving = nil
        tile?.alphaValue = 1
    }

    private static func staysInPlace(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isApplicationKey])
        return values?.isApplication == true || (values?.isDirectory == true && values?.isPackage != true)
    }

    private func append(_ fresh: [URL], pinned: Bool) {
        let fresh = fresh.filter { url in !entries.contains { $0.url == url } }
        guard !fresh.isEmpty else { return }
        entries += fresh.map { ShelfEntry(path: $0.path, pinned: pinned) }
        reload()
        onAdd?()
    }

    /// Copies or moves files into the shelf's folder, away from the main thread.
    private nonisolated static func place(_ files: [URL], mode: IslandShelfMode) async -> [URL] {
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var placed: [URL] = []
        for file in files {
            if file.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/") {
                placed.append(file)
                continue
            }
            let target = freeName(for: file.lastPathComponent, in: folder)
            do {
                if mode == .move { try manager.moveItem(at: file, to: target) } else { try manager.copyItem(at: file, to: target) }
                placed.append(target)
            } catch {
                // Not allowed or gone: keep pointing at it rather than lose it.
                placed.append(file)
            }
        }
        return placed
    }

    /// `name`, or "name 2", "name 3"… when it is taken.
    private nonisolated static func freeName(for name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = folder.appendingPathComponent(name)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            candidate = folder.appendingPathComponent(next)
            number += 1
        }
        return candidate
    }

    /// Off the shelf. Only a file the shelf owns (its own copy, or one moved into it) goes
    /// to the Trash, so nothing is lost for good; an app or file elsewhere stays put.
    private func remove(_ urls: [URL]) {
        take(urls)
        discard(urls)
        reload()
    }

    /// Off the shelf after a drag out. The app that got them may still be copying one after
    /// another, so what the shelf owns goes to the Trash the next time the helper starts.
    private func draggedOut(_ urls: [URL]) {
        take(urls)
        let owned = urls.filter(Self.owns).map(\.path)
        if !owned.isEmpty {
            left += owned
            IslandStore.save(left, as: "shelf-left.json")
        }
        reload()
    }

    private func take(_ urls: [URL]) {
        let paths = Set(urls.map(\.path))
        entries.removeAll { paths.contains($0.path) }
    }

    private func setPinned(_ urls: [URL], _ pinned: Bool) {
        let paths = Set(urls.map(\.path))
        for index in entries.indices where paths.contains(entries[index].path) { entries[index].pinned = pinned }
        reload()
    }

    /// Clears what is kept for a moment; pinned things stay.
    @objc private func clearAll() {
        let gone = entries.filter { !$0.pinned }.map(\.url)
        entries.removeAll { !$0.pinned }
        discard(gone)
        reload()
    }

    private func discard(_ files: [URL]) {
        for file in files where Self.owns(file) && FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.trashItem(at: file, resultingItemURL: nil)
        }
    }

    private func reload() {
        IslandStore.save(entries, as: "shelf.json")
        empty.isHidden = !entries.isEmpty
        let pinned = entries.filter(\.pinned).map { tile(for: $0) }
        let loose = entries.filter { !$0.pinned }.map { tile(for: $0) }
        // Headings only when there are both kinds.
        let both = !pinned.isEmpty && !loose.isEmpty
        grid.show(groups: [
            TileGroup(title: both ? L10n.Island.shelfPinned : nil, symbol: "pin", tiles: pinned),
            TileGroup(title: both ? L10n.Island.shelfLoose : nil, symbol: "tray", tiles: loose)
        ])
    }

    private func tile(for entry: ShelfEntry) -> FileTile {
        let tile = FileTile(url: entry.url, thumbnail: !entry.pinned)
        tile.isPinned = entry.pinned
        if entry.url == arriving { tile.alphaValue = 0 }
        tile.onClick = { NSWorkspace.shared.open($0.url) }
        if !entry.pinned { tile.onDraggedOut = { [weak self] in self?.draggedOut($0.map(\.url)) } }
        tile.menuProvider = { [weak self] tile in
            let urls = tile.picked.map(\.url)
            let menu = NSMenu()
            menu.addItem(ClosureMenuItem(L10n.Common.open) { urls.forEach { NSWorkspace.shared.open($0) } })
            menu.addItem(ClosureMenuItem(tile.isPinned ? L10n.Island.shelfUnpin : L10n.Island.shelfPin) {
                self?.setPinned(urls, !tile.isPinned)
            })
            menu.addItem(ClosureMenuItem(L10n.Island.showInFinder) { NSWorkspace.shared.activateFileViewerSelecting(urls) })
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(L10n.Island.remove) { self?.remove(urls) })
            return menu
        }
        return tile
    }
}

// MARK: - Screenshots

/// The latest screenshots from the folder macOS saves them in, newest first. Reading that
/// folder (the Desktop by default) makes macOS ask for access the first time.
@MainActor
final class ScreenshotsContent: NSObject, IslandContent {
    let view = NSView()
    private let grid = TileGrid()
    private let message = NSView()
    private var placeholder: NSView?

    override init() {
        super.init()
        let reveal = IslandUI.textButton(L10n.Island.showInFinder, target: self, action: #selector(openFolder))
        stacked(header: tabHeader(L10n.Island.tabScreenshots, button: reveal), body: grid, in: view)
        IslandUI.pin(message, in: grid)
    }

    /// Where screenshots go: the screencapture "location" setting, or the Desktop.
    private var folder: URL {
        let saved = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        if let saved, !saved.isEmpty {
            return URL(fileURLWithPath: (saved as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    @objc private func openFolder() { NSWorkspace.shared.open(folder) }

    func willShow() {
        let folder = self.folder
        Task.detached(priority: .userInitiated) {
            let result = Self.screenshots(in: folder)
            await MainActor.run { self.show(result) }
        }
    }

    private func show(_ result: Result<[URL], Error>) {
        placeholder?.removeFromSuperview()
        switch result {
        case .success(let urls):
            grid.show(urls.map { url in
                let tile = FileTile(url: url, thumbnail: true)
                tile.onClick = { NSWorkspace.shared.open($0.url) }
                return tile
            })
            if urls.isEmpty { showMessage(IslandUI.placeholder(symbol: "camera.viewfinder", text: L10n.Island.screenshotsEmpty)) }
        case .failure:
            grid.show([])
            let button = IslandUI.textButton(L10n.Island.openSettings, target: self, action: #selector(openSettings))
            showMessage(IslandUI.placeholder(symbol: "lock", text: L10n.Island.accessDenied, button: button))
        }
    }

    private func showMessage(_ view: NSView) {
        IslandUI.pin(view, in: message)
        placeholder = view
    }

    @objc private func openSettings() { IslandUI.openPrivacySettings("Privacy_FilesAndFolders") }

    /// Screenshots carry the kMDItemIsScreenCapture attribute, whatever their name or language.
    nonisolated private static func screenshots(in folder: URL) -> Result<[URL], Error> {
        do {
            let keys: [URLResourceKey] = [.creationDateKey]
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                     options: [.skipsHiddenFiles])
            let shots = files.filter { url in
                getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
            }
            let dated = shots.map { url in
                (url, (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
            }
            return .success(dated.sorted { $0.1 > $1.1 }.prefix(12).map(\.0))
        } catch {
            return .failure(error)
        }
    }
}
