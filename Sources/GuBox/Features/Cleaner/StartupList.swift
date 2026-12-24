import Foundation
import GuBoxClean
import GuBoxKit
import Observation

/// What opens or runs by itself on this Mac. Read when its page opens.
@MainActor
@Observable
final class StartupList {
    private(set) var items: [StartupItem] = []
    private(set) var isReady = false
    /// The items macOS is being asked to change.
    private(set) var changing: Set<String> = []
    /// The name of an item that macOS did not change, to tell the user.
    var refused: String?

    /// Names of what was switched off here: after the next login macOS no longer says them.
    private static let namesKey = "cleaner.startup.names"

    func load() async {
        let names = Self.names
        items = await Task.detached(priority: .userInitiated) { Self.scanner().scan(names: names) }.value
        isReady = true
    }

    func set(_ item: StartupItem, isOn: Bool) async {
        guard changing.insert(item.id).inserted else { return }
        if !isOn { Self.names.merge(item.labels.map { ($0, item.name) }) { $1 } }
        let isDone = await Task.detached(priority: .userInitiated) { Self.scanner().set(item, isOn: isOn) }.value
        await load()
        changing.remove(item.id)
        if !isDone { refused = item.name }
    }

    private static var names: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: namesKey) }
    }

    private nonisolated static func scanner() -> StartupScanner {
        StartupScanner(home: FileManager.default.homeDirectoryForCurrentUser, apps: .onThisMac(), own: GuBoxProcess.dashboardID)
    }
}
