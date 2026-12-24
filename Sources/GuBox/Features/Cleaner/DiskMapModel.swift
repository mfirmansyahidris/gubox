import Foundation
import GuBoxClean
import Observation

/// The disk map: one folder at a time, measured when it is opened and kept while the window
/// is open.
@MainActor
@Observable
final class DiskMapModel {
    private(set) var path: [DiskMap.Place] = [.mac]
    private(set) var known: [DiskMap.Place: [MapEntry]] = [:]
    private(set) var measuring: DiskMap.Place?
    /// What the opened folders already told about their insides.
    private var inside: [DiskMap.Place: [String: UInt64]] = [:]

    var place: DiskMap.Place { path.last ?? .mac }
    var entries: [MapEntry] { known[place] ?? [] }
    var isMeasured: Bool { measuring != place && known[place] != nil }

    func open(_ entry: MapEntry) {
        let place: DiskMap.Place
        switch entry.kind {
        case .hidden: place = .hidden
        case .folder:
            guard let url = entry.url else { return }
            place = .folder(url)
        case .file, .smaller: return
        }
        inside[place] = entry.inside
        path.append(place)
    }

    func back() { if path.count > 1 { path.removeLast() } }

    /// Three folders at a time, so that the Mac stays free for other work. Stops when another
    /// folder is opened or the page goes away.
    func load() async {
        let place = place
        guard known[place] == nil else { return }
        measuring = place
        defer { if measuring == place { measuring = nil } }
        let map = DiskMap(home: FileManager.default.homeDirectoryForCurrentUser, readsProtected: Cleaner.hasFullDiskAccess)
        let sizes = inside[place] ?? [:]
        var entries = await Task.detached(priority: .utility) { map.entries(in: place, inside: sizes) }.value
        guard !Task.isCancelled else { return }
        known[place] = DiskMap.sorted(entries)
        await withTaskGroup(of: MapEntry.self) { group in
            var waiting = entries.filter { $0.bytes == nil }[...]
            func next() {
                guard let entry = waiting.popFirst() else { return }
                group.addTask(priority: .utility) { map.measured(entry) }
            }
            for _ in 0..<3 { next() }
            for await entry in group where !Task.isCancelled {
                if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
                known[place] = DiskMap.sorted(entries)
                next()
            }
        }
        // Half a list would look like the whole one.
        if Task.isCancelled { known[place] = nil }
    }

    /// After files moved.
    func forget() {
        known = [:]
        inside = [:]
    }
}
