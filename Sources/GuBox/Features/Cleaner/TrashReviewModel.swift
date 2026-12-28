import Foundation
import GuBoxClean
import GuBoxKit
import Observation

/// What is in the Trash. What can go is ticked from the start, everything else is not.
@MainActor
@Observable
final class TrashReviewModel {
    private(set) var items: [TrashItem] = []
    private(set) var isReady = false
    private(set) var round = 0
    var selection: Set<String> = []
    /// Seen before, so a tick the user took away does not come back.
    private var known: Set<String> = []

    var suggested: [TrashItem] { items.filter(\.reason.isSuggested) }
    var others: [TrashItem] { items.filter { !$0.reason.isSuggested } }
    var selected: [TrashItem] { items.filter { selection.contains($0.id) } }

    /// Reads whole files only to compare them with one of the same size elsewhere. Stops when
    /// the page goes away.
    func load(removals: [Removal]) async {
        let own = GuBoxProcess.dashboardID
        let reading = Task.detached(priority: .userInitiated) {
            TrashReview(home: FileManager.default.homeDirectoryForCurrentUser, apps: .onThisMac(), own: own, removals: removals).scan() ?? []
        }
        let found = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
        guard !Task.isCancelled else { return }
        items = found
        selection.formIntersection(items.map(\.id))
        selection.formUnion(suggested.map(\.id).filter { !known.contains($0) })
        known = Set(items.map(\.id))
        isReady = true
    }

    func reload() { round += 1 }
}
