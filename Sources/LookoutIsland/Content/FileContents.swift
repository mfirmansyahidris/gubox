import AppKit
import LookoutKit

/// A header line above a tab's content: a caption on the left, an optional button on the right.
@MainActor
private func header(_ text: String, button: NSButton?) -> NSView {
    let caption = IslandUI.label(text, size: 11, color: IslandUI.secondary)
    let row = NSStackView(views: [caption, NSView()] + (button.map { [$0] } ?? []))
    row.orientation = .horizontal
    row.translatesAutoresizingMaskIntoConstraints = false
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

/// Files kept for a moment: dropped on the notch or here, dragged out later. A file
/// leaves the shelf once it is dropped somewhere else.
@MainActor
final class ShelfContent: NSObject, IslandContent {
    let view = NSView()
    private let grid = TileGrid()
    private let empty = IslandUI.placeholder(symbol: "tray.and.arrow.down", text: L10n.Island.shelfEmpty)
    private var urls: [URL] = (IslandStore.load("shelf.json", as: [String].self) ?? []).map(URL.init(fileURLWithPath:))
    /// New files arrived.
    var onAdd: (() -> Void)?

    override init() {
        super.init()
        let clear = IslandUI.textButton(L10n.Island.clear, target: self, action: #selector(clearAll))
        stacked(header: header(L10n.Island.tabShelfCaption, button: clear), body: grid, in: view)
        IslandUI.pin(empty, in: grid)
        grid.onDrop = { [weak self] in self?.add($0) }
    }

    func willShow() {
        // Files moved or deleted elsewhere drop off.
        urls = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        reload()
    }

    func add(_ new: [URL]) {
        let fresh = new.filter { !urls.contains($0) }
        urls += fresh
        reload()
        if !fresh.isEmpty { onAdd?() }
    }

    private func remove(_ url: URL) {
        urls.removeAll { $0 == url }
        reload()
    }

    @objc private func clearAll() {
        urls.removeAll()
        reload()
    }

    private func reload() {
        IslandStore.save(urls.map(\.path), as: "shelf.json")
        empty.isHidden = !urls.isEmpty
        grid.show(urls.map { url in
            let tile = FileTile(url: url, thumbnail: true)
            tile.onClick = { NSWorkspace.shared.open($0.url) }
            tile.onDraggedOut = { [weak self] in self?.remove($0.url) }
            tile.menuProvider = { [weak self] tile in
                let menu = NSMenu()
                menu.addItem(ClosureMenuItem(L10n.Common.open) { NSWorkspace.shared.open(tile.url) })
                menu.addItem(ClosureMenuItem(L10n.Island.showInFinder) { NSWorkspace.shared.activateFileViewerSelecting([tile.url]) })
                menu.addItem(ClosureMenuItem(L10n.Island.remove) { self?.remove(tile.url) })
                return menu
            }
            return tile
        })
    }
}

// MARK: - Launcher

/// Apps, folders and files one click away. Drop them here to add them.
@MainActor
final class LauncherContent: IslandContent {
    let view = NSView()
    private let grid = TileGrid()
    private let empty = IslandUI.placeholder(symbol: "square.grid.2x2", text: L10n.Island.launcherEmpty)
    private var urls: [URL] = (IslandStore.load("launcher.json", as: [String].self) ?? []).map(URL.init(fileURLWithPath:))

    init() {
        stacked(header: header(L10n.Island.tabLauncherCaption, button: nil), body: grid, in: view)
        IslandUI.pin(empty, in: grid)
        grid.onDrop = { [weak self] new in
            guard let self else { return }
            for url in new where !self.urls.contains(url) { self.urls.append(url) }
            self.reload()
        }
    }

    func willShow() { reload() }

    private func reload() {
        IslandStore.save(urls.map(\.path), as: "launcher.json")
        empty.isHidden = !urls.isEmpty
        grid.show(urls.map { url in
            let tile = FileTile(url: url)
            tile.onClick = { NSWorkspace.shared.open($0.url) }
            tile.menuProvider = { [weak self] tile in
                let menu = NSMenu()
                menu.addItem(ClosureMenuItem(L10n.Island.showInFinder) { NSWorkspace.shared.activateFileViewerSelecting([tile.url]) })
                menu.addItem(ClosureMenuItem(L10n.Island.remove) {
                    self?.urls.removeAll { $0 == tile.url }
                    self?.reload()
                })
                return menu
            }
            return tile
        })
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
        stacked(header: header(L10n.Island.tabScreenshotsCaption, button: reveal), body: grid, in: view)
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
