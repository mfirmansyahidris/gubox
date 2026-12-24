import Foundation
import GuBoxClean
import Observation

/// The user's big files. Nothing is ticked until the user does.
@MainActor
@Observable
final class LargeFiles {
    enum Size: Int64, CaseIterable {
        case hundredMB = 100_000_000, halfGB = 500_000_000, oneGB = 1_000_000_000
    }

    enum Age: Int, CaseIterable {
        case any = 0, halfYear = 6, year = 12
    }

    private(set) var files: [UserFile] = []
    private(set) var unread: [String] = []
    private(set) var isReady = false
    private(set) var round = 0
    var size = Size.hundredMB
    var age = Age.any
    var selection: Set<String> = []

    var shown: [UserFile] {
        let limit = age == .any ? nil : Calendar.current.date(byAdding: .month, value: -age.rawValue, to: Date())
        return files.filter { $0.bytes >= UInt64(size.rawValue) && (limit == nil || $0.lastUsed < limit!) }
    }

    /// Only what the user can see goes.
    var selected: [UserFile] { shown.filter { selection.contains($0.id) } }

    func load() async {
        let reading = Task.detached(priority: .userInitiated) {
            UserFiles(home: FileManager.default.homeDirectoryForCurrentUser).scan(atLeast: Size.hundredMB.rawValue)
        }
        let found = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
        guard !Task.isCancelled else { return }
        files = found.files
        unread = found.unread
        selection.formIntersection(files.map(\.id))
        isReady = true
    }

    func reload() { round += 1 }
}
