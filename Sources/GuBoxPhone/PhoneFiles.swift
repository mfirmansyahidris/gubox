import Foundation

/// The phone's files by path. With one storage its folders are at the top; a phone with an SD
/// card has a folder for each.
public final class PhoneFiles: DriveFiles {
    private struct Folder: Hashable {
        let storage: UInt32
        let handle: UInt32
    }
    private enum Place {
        /// Above the storages, on a phone with more than one.
        case all
        case storage(PhoneStorage)
        case item(PhoneItem, storage: UInt32)
    }

    private let phone: MTPDevice
    private let lock = NSRecursiveLock()
    private var storages: [PhoneStorage]
    private var storagesRead = Date()
    private var lists: [Folder: (read: Date, items: [PhoneItem])] = [:]
    /// Finder asks for the same folder many times in a row; a new photo shows up after this long.
    private static let listLife: TimeInterval = 15

    public init(_ phone: MTPDevice) throws {
        self.phone = phone
        storages = try phone.storages()
    }

    /// False while the phone is locked or only charges.
    var isUnlocked: Bool { !storages.isEmpty }

    // MARK: - DriveFiles

    public func item(at path: [String]) throws -> DriveItem? {
        try locked {
            switch try place(path) {
            case .all, .storage: DriveItem(name: path.last ?? "", isFolder: true, size: 0)
            case .item(let item, _): DriveItem(item)
            case nil: nil
            }
        }
    }

    public func children(of path: [String]) throws -> [DriveItem] {
        try locked {
            if case .all = try place(path) { return storages.map { DriveItem(name: title($0), isFolder: true, size: 0) } }
            return try list(folder(path)).map(DriveItem.init)
        }
    }

    public func read(_ path: [String], from offset: UInt64, count: Int) throws -> Data {
        // Only finding it holds the others up, not reading it.
        guard case .item(let item, _) = try locked({ try place(path) }), !item.isFolder else { throw PhoneError.notFound }
        guard offset < item.size else { return Data() }
        return try phone.read(item.handle, from: offset, count: Int(min(UInt64(count), item.size - offset)))
    }

    public func write(_ file: FileHandle, size: UInt64, to path: [String]) throws {
        try locked {
            guard let name = path.last else { throw PhoneError.notSupported }
            let folder = try folder(path.dropLast())
            let old = try list(folder).first { $0.name == name }
            if old?.isFolder == true { throw PhoneError.exists }
            storages = try phone.storages()
            guard let free = storages.first(where: { $0.id == folder.storage })?.free, size <= free else { throw PhoneError.full }

            // The old file stays until the new one is there. An empty one is only Finder's start of a copy.
            var handle: UInt32
            if let old, old.size > 0 {
                handle = try send(file, size: size, named: ".gubox-\(UUID().uuidString)", to: folder)
                do {
                    try phone.delete(old.handle)
                    try phone.rename(handle, to: name)
                } catch {
                    lists[folder] = nil
                    throw error
                }
            } else {
                if let old { try phone.delete(old.handle) }
                lists[folder]?.items.removeAll { $0.name == name }
                handle = try send(file, size: size, named: name, to: folder)
            }
            lists[folder]?.items.removeAll { $0.name == name }
            lists[folder]?.items.append(PhoneItem(handle: handle, name: name, isFolder: false, size: size, modified: Date()))
            storagesRead = .distantPast
        }
    }

    private func send(_ file: FileHandle, size: UInt64, named name: String, to folder: Folder) throws -> UInt32 {
        do {
            return try phone.send(file, size: size, named: name, to: folder.handle, in: folder.storage)
        } catch {
            // The phone may have kept a part of it.
            lists[folder] = nil
            if let part = try? list(folder).first(where: { $0.name == name }) { try? phone.delete(part.handle) }
            lists[folder] = nil
            throw error
        }
    }

    public func makeFolder(_ path: [String]) throws {
        try locked {
            guard let name = path.last else { throw PhoneError.exists }
            let parent = try folder(path.dropLast())
            if try list(parent).contains(where: { $0.name == name }) { throw PhoneError.exists }
            let handle = try phone.makeFolder(name, in: parent.handle, storage: parent.storage)
            lists[parent]?.items.append(PhoneItem(handle: handle, name: name, isFolder: true, size: 0, modified: Date()))
        }
    }

    public func delete(_ path: [String]) throws {
        try locked {
            guard let place = try place(path) else { throw PhoneError.notFound }
            // Never a whole storage.
            guard case .item(let item, let storage) = place else { throw PhoneError.notSupported }
            let parent = try folder(path.dropLast())
            try phone.delete(item.handle)
            lists[parent]?.items.removeAll { $0.handle == item.handle }
            lists[Folder(storage: storage, handle: item.handle)] = nil
            storagesRead = .distantPast
        }
    }

    public func move(_ path: [String], to new: [String]) throws {
        try locked {
            guard case .item(let item, _) = try place(path), let name = new.last else { throw PhoneError.notFound }
            let from = try folder(path.dropLast()), to = try folder(new.dropLast())
            if try list(to).contains(where: { $0.name == name && $0.handle != item.handle }) { throw PhoneError.exists }
            // Whatever happens halfway, the phone is asked again.
            defer { lists[from] = nil; lists[to] = nil }
            if from != to { try phone.move(item.handle, to: to.handle, in: to.storage) }
            // Not `!=`: that takes é written in two ways as the same.
            if !item.name.utf16.elementsEqual(name.utf16) { try phone.rename(item.handle, to: name) }
        }
    }

    public func space() throws -> (total: UInt64, free: UInt64) {
        try locked {
            if -storagesRead.timeIntervalSinceNow > 5 {
                storages = try phone.storages()
                storagesRead = Date()
            }
            return storages.reduce((0, 0)) { ($0.0 + $1.total, $0.1 + $1.free) }
        }
    }

    // MARK: - Finding

    private func locked<T>(_ work: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        do { return try work() } catch PhoneError.notFound {
            // Something changed on the phone itself.
            lists = [:]
            throw PhoneError.notFound
        }
    }

    private func place(_ path: [String]) throws -> Place? {
        var names = path[...]
        guard let first = storages.first else { throw PhoneError.notFound }
        var storage = first
        if storages.count > 1 {
            guard let name = names.popFirst() else { return .all }
            guard let found = storages.first(where: { title($0) == name }) else { return nil }
            storage = found
        }
        var place = Place.storage(storage), handle = MTPDevice.top
        for name in names {
            if case .item(let item, _) = place, !item.isFolder { return nil }
            guard let item = try list(Folder(storage: storage.id, handle: handle)).first(where: { $0.name == name }) else { return nil }
            place = .item(item, storage: storage.id)
            handle = item.handle
        }
        return place
    }

    private func folder(_ path: some Collection<String>) throws -> Folder {
        switch try place(Array(path)) {
        case .storage(let storage): return Folder(storage: storage.id, handle: MTPDevice.top)
        case .item(let item, let storage) where item.isFolder: return Folder(storage: storage, handle: item.handle)
        case .all: throw PhoneError.notSupported
        case .item, nil: throw PhoneError.notFound
        }
    }

    private func list(_ folder: Folder) throws -> [PhoneItem] {
        if let known = lists[folder], -known.read.timeIntervalSinceNow < Self.listLife { return known.items }
        let items = try phone.children(of: folder.handle, in: folder.storage).filter { !$0.name.contains("/") && $0.name != "." && $0.name != ".." }
        lists[folder] = (Date(), items)
        return items
    }

    private func title(_ storage: PhoneStorage) -> String {
        let name = storage.name.replacingOccurrences(of: "/", with: "-")
        let isTaken = storages.contains { $0.id != storage.id && $0.name == storage.name }
        return name.isEmpty || isTaken ? "\(name.isEmpty ? "Storage" : name) \(String(storage.id, radix: 16))" : name
    }
}

private extension DriveItem {
    init(_ item: PhoneItem) {
        self.init(name: item.name, isFolder: item.isFolder, size: item.isFolder ? 0 : item.size, modified: item.modified)
    }
}
