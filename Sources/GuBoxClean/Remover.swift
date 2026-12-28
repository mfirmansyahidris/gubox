import Foundation

/// Moves files to the Trash together, in one folder that says guBOX put them there, and puts
/// them back where they were. From there, and only from there, they can be deleted for good.
public struct Remover: Sendable {
    public struct Outcome: Sendable, Equatable {
        /// Nil when nothing moved.
        public var removal: Removal?
        /// Names of what is still there, in part or whole.
        public var failed: [String] = []
        public var error: MoveError?
    }

    public struct RestoreOutcome: Sendable, Equatable {
        /// Names of what something else has taken the place of. It stays in the Trash.
        public var inTheWay: [String] = []
        public var error: MoveError?
    }

    private let home: URL
    private let work: URL
    private let log: RemovalLog
    private let mover: any FileMover

    /// `store` is guBOX's folder in Application Support.
    public init(home: URL, store: URL, mover: any FileMover = SystemMover()) {
        self.home = home
        self.work = store.appendingPathComponent("Removing", isDirectory: true)
        self.log = RemovalLog(file: store.appendingPathComponent("Removed.json"), work: work)
        self.mover = mover
    }

    /// What can still be put back, the newest first.
    public func removals() -> [Removal] { log.read() }

    /// Moves an app, when there is one, and then the items. If the app cannot move, nothing does.
    /// Leaves out what an app has opened since the scan.
    public func remove(_ items: [CleanItem], app: URL? = nil, name: String, folderName: String, running: Set<String>) -> Outcome {
        let running = Set(running.map { $0.lowercased() })
        var outcome = Outcome()
        let id = UUID()
        let safeName = String(folderName.map { "/:".contains($0) ? "-" : $0 })
        let folder = work.appendingPathComponent(id.uuidString).appendingPathComponent(safeName, isDirectory: true)
        var removal = Removal(id: id, name: name, date: Date(), bytes: 0, folder: folder.path, files: [])
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let app {
                removal.bytes += FolderSize.bytes(of: app)
                try take(app, into: &removal)
            }
        } catch {
            clear(folder)
            log.forget(id)
            outcome.error = error as? MoveError ?? .failed
            return outcome
        }
        for item in items {
            guard !item.isOpen(running) else { outcome.failed.append(item.name); continue }
            var left: UInt64 = 0
            for url in item.urls where Self.exists(url) {
                do {
                    guard item.isUserFile ? isUserFile(url) : isInLibrary(url) else { throw MoveError.failed }
                    try take(url, into: &removal)
                } catch {
                    left += FolderSize.bytes(of: url)
                    if outcome.failed.last != item.name { outcome.failed.append(item.name) }
                }
            }
            removal.bytes += item.bytes - min(left, item.bytes)
        }
        guard !removal.files.isEmpty else {
            clear(folder)
            log.forget(id)
            return outcome
        }
        do {
            removal.folder = try mover.trash(folder).path
            try? log.save(removal)
            clear(folder)
            outcome.removal = removal
        } catch {
            // Not in the Trash, so back to where it was.
            _ = putBack(removal, from: folder)
            outcome.error = .failed
        }
        return outcome
    }

    public func restore(_ removal: Removal) -> RestoreOutcome {
        do {
            let (removal, folder) = try takeOut(removal)
            return putBack(removal, from: folder)
        } catch {
            return RestoreOutcome(error: error as? MoveError ?? .failed)
        }
    }

    /// Deletes for good what is in the Trash. Nil when all of it is gone; what macOS keeps from
    /// being deleted is in the Trash again.
    public func erase(_ removal: Removal) -> MoveError? {
        do {
            var (removal, folder) = try takeOut(removal)
            let isAllGone = erase(&removal, in: folder)
            clear(folder)
            if Self.exists(folder) { backToTrash(removal, from: folder) } else { log.forget(removal.id) }
            return isAllGone ? nil : .failed
        } catch {
            return error as? MoveError ?? .failed
        }
    }

    // MARK: - Steps

    /// The last check, whatever a scan says: only something inside a folder of the user's
    /// Library, never such a folder itself, a link or what belongs to macOS.
    private func isInLibrary(_ url: URL) -> Bool {
        let library = home.appendingPathComponent("Library").pathComponents, parts = url.pathComponents
        return parts.starts(with: library) && parts.count >= library.count + 2 && !parts.contains("..")
            && !BundleID.isApple(url.lastPathComponent) && Files.isPlain(url)
    }

    /// Only a single file in a folder such as Downloads, never a folder.
    private func isUserFile(_ url: URL) -> Bool {
        let home = home.pathComponents, parts = url.pathComponents
        guard parts.starts(with: home), parts.count >= home.count + 2 else { return false }
        let inside = parts.dropFirst(home.count)
        var info = stat()
        return UserFiles.folders.contains(inside.first ?? "") && !inside.contains { $0.hasPrefix(".") }
            && lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }

    /// Into the folder, under the path it had. The list is saved each time, so that nothing is
    /// lost track of if guBOX quits halfway.
    private func take(_ url: URL, into removal: inout Removal) throws {
        let isAtHome = url.path.hasPrefix(home.path + "/")
        let place = String(url.path.dropFirst(isAtHome ? home.path.count + 1 : 1))
        let target = URL(fileURLWithPath: removal.folder).appendingPathComponent(place)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        removal.files.append(.init(path: url.path, place: place))
        do {
            try log.save(removal)
            try mover.move(url, into: target.deletingLastPathComponent())
        } catch {
            removal.files.removeLast()
            try? log.save(removal)
            throw error
        }
    }

    /// Out of the Trash, where only Finder may work, into guBOX's own folder.
    private func takeOut(_ removal: Removal) throws -> (Removal, URL) {
        guard removal.isThere else {
            log.forget(removal.id)
            throw MoveError.failed
        }
        let source = URL(fileURLWithPath: removal.folder, isDirectory: true)
        let place = work.appendingPathComponent(removal.id.uuidString, isDirectory: true)
        let folder = place.appendingPathComponent(source.lastPathComponent, isDirectory: true)
        if source.path != folder.path {
            do {
                try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                try mover.move(source, into: place)
            } catch {
                clear(folder)
                throw error
            }
        }
        var removal = removal
        removal.folder = folder.path
        try? log.save(removal)
        return (removal, folder)
    }

    /// What is left goes to the Trash again, and can be tried again.
    private func backToTrash(_ removal: Removal, from folder: URL) {
        var removal = removal
        removal.bytes = removal.files.reduce(0) { $0 + FolderSize.bytes(of: folder.appendingPathComponent($1.place)) }
        if let place = try? mover.trash(folder) { removal.folder = place.path }
        if removal.files.isEmpty { log.forget(removal.id) } else { try? log.save(removal) }
        clear(folder)
    }

    /// Deletes each file, the app first. If the app stays, so does the rest, to be put back
    /// together. False when something is left.
    private func erase(_ removal: inout Removal, in folder: URL) -> Bool {
        var isAllGone = true
        var whole: [Removal.File] = []
        for (index, file) in removal.files.enumerated() {
            let url = folder.appendingPathComponent(file.place), bytes = FolderSize.bytes(of: url)
            guard Self.exists(url) else { continue }
            do {
                try mover.erase(url)
            } catch {
                isAllGone = false
                // Half of it is of no use where it was.
                guard FolderSize.bytes(of: url) == bytes else { continue }
                if index == 0, url.pathExtension == "app" { return false }
                whole.append(file)
            }
        }
        removal.files = whole
        return isAllGone
    }

    private func putBack(_ removal: Removal, from folder: URL) -> RestoreOutcome {
        var outcome = RestoreOutcome()
        var rest: [Removal.File] = []
        for file in removal.files {
            let source = folder.appendingPathComponent(file.place), target = URL(fileURLWithPath: file.path)
            guard Self.exists(source) else { continue }
            guard !Self.exists(target) else {
                outcome.inTheWay.append(target.lastPathComponent)
                rest.append(file)
                continue
            }
            do {
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try mover.move(source, into: target.deletingLastPathComponent())
            } catch {
                outcome.error = error as? MoveError ?? .failed
                rest.append(file)
            }
        }
        guard !rest.isEmpty else {
            clear(folder)
            log.forget(removal.id)
            return outcome
        }
        var removal = removal
        removal.files = rest
        backToTrash(removal, from: folder)
        return outcome
    }

    /// Takes away the empty folders a move leaves. `rmdir` refuses one that holds anything.
    private func clear(_ folder: URL) {
        var folders = [folder.deletingLastPathComponent(), folder]
        let inside = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        for case let url as URL in inside ?? .init() {
            if url.lastPathComponent == ".DS_Store" { unlink(url.path); continue }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isDirectory == true, values?.isSymbolicLink != true { folders.append(url) } else { return }
        }
        for folder in folders.reversed() { rmdir(folder.path) }
        rmdir(work.path)
    }

    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }
}
