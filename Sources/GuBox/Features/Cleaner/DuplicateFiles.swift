import Foundation
import GuBoxClean
import Observation

/// The user's files that are there more than once. Nothing is ticked until the user does.
@MainActor
@Observable
final class DuplicateFiles {
    private(set) var groups: [DuplicateGroup] = []
    private(set) var unread: [String] = []
    private(set) var isReady = false
    private(set) var round = 0
    var selection: Set<String> = []

    var copies: [UserFile] { groups.flatMap(\.copies) }
    var selected: [UserFile] { copies.filter { selection.contains($0.id) } }

    /// Reads whole files only when they have the same size and the same ends. Stops when the
    /// page goes away.
    func load() async {
        let reading = Task.detached(priority: .utility) {
            let found = UserFiles(home: FileManager.default.homeDirectoryForCurrentUser).scan(atLeast: Duplicates.minimum, skipsProjects: true)
            return (Duplicates.find(in: found.files), found.unread)
        }
        let found = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
        guard !Task.isCancelled else { return }
        (groups, unread) = found
        selection.formIntersection(copies.map(\.id))
        isReady = true
    }

    /// What can still go: a copy stays when the file it is a copy of is no longer there.
    func removable(_ files: [UserFile]) -> [UserFile] {
        let ids = Set(files.map(\.id))
        return groups.flatMap { $0.removable(ids) }
    }

    func reload() { round += 1 }
}
