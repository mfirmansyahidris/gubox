import AppKit
import GuBoxClean
import GuBoxKit
import Observation

/// What Cleaner moved to the Trash and can still put back.
@MainActor
@Observable
final class TrashedFiles {
    /// Something to tell the user, in an alert.
    struct Problem: Equatable {
        let title: String
        let detail: String
        /// The list in Privacy & Security where guBOX can be allowed.
        var settings: String?
    }

    private(set) var removals: [Removal] = []
    private(set) var isWorking = false
    var problem: Problem?
    private let remover: Remover

    init() {
        let files = FileManager.default
        remover = Remover(
            home: files.homeDirectoryForCurrentUser,
            store: files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("guBOX", isDirectory: true)
        )
    }

    /// The Trash may have been emptied.
    func refresh() {
        guard !isWorking else { return }
        removals = remover.removals()
    }

    func remove(_ items: [CleanItem], app: URL? = nil, name: String, saysWhatStayed: Bool = false) async -> Remover.Outcome {
        isWorking = true
        let remover = remover, running = Cleaner.running, folder = L10n.Cleaner.folder(name)
        let outcome = await Task.detached(priority: .userInitiated) {
            remover.remove(items, app: app, name: name, folderName: folder, running: running)
        }.value
        isWorking = false
        refresh()
        if let error = outcome.error {
            show(error, title: L10n.Cleaner.notMoved(name))
        } else if saysWhatStayed, outcome.removal == nil {
            show(.failed, title: L10n.Cleaner.notMoved(name))
        } else if saysWhatStayed, !outcome.failed.isEmpty {
            problem = Problem(title: L10n.Cleaner.movedInPart(name), detail: L10n.Cleaner.movedInPartDetail)
        }
        return outcome
    }

    func restore(_ removal: Removal) async {
        guard !isWorking else { return }
        isWorking = true
        let remover = remover
        let outcome = await Task.detached(priority: .userInitiated) { remover.restore(removal) }.value
        isWorking = false
        refresh()
        if let error = outcome.error {
            show(error, title: L10n.Cleaner.notRestored(removal.name))
        } else if !outcome.inTheWay.isEmpty {
            problem = Problem(title: L10n.Cleaner.restoredInPart(removal.name), detail: L10n.Cleaner.inTheWay(outcome.inTheWay))
        }
    }

    /// What guBOX put in the Trash, for good.
    func erase(_ removal: Removal) async {
        guard !isWorking else { return }
        isWorking = true
        let remover = remover
        let error = await Task.detached(priority: .userInitiated) { remover.erase(removal) }.value
        isWorking = false
        refresh()
        if error == .failed { showStayed(removal.name) } else if let error { show(error, title: L10n.Cleaner.notDeleted(removal.name)) }
    }

    /// Anything in the Trash, for good.
    func erase(_ items: [TrashItem]) async {
        isWorking = true
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleURL?.path)
        let stayed = await Task.detached(priority: .userInitiated) {
            TrashReview.erase(items, in: FileManager.default.homeDirectoryForCurrentUser, running: running)
        }.value
        isWorking = false
        refresh()
        if !stayed.isEmpty { showStayed(stayed.count == 1 ? stayed[0] : L10n.Cleaner.itemCount(stayed.count)) }
    }

    private func showStayed(_ name: String) {
        problem = Problem(title: L10n.Cleaner.notDeleted(name), detail: L10n.Cleaner.trashStays, settings: "Privacy_AppBundles")
    }

    private func show(_ error: MoveError, title: String) {
        switch error {
        case .cancelled: break
        case .notAllowed: problem = Problem(title: title, detail: L10n.Cleaner.needsFinder, settings: "Privacy_Automation")
        case .failed: problem = Problem(title: title, detail: L10n.Cleaner.nothingLost)
        }
    }
}
