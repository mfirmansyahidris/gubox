import AppKit
import GuBoxKit

/// One tab's view. Each is made the first time its tab shows and kept while the helper
/// runs, so switching tabs or closing the island keeps its state (the shell, the note…).
@MainActor
protocol IslandContent: AnyObject {
    var view: NSView { get }
    /// Gets the keyboard when the tab shows.
    var firstResponder: NSResponder? { get }
    /// The tab is about to show: refresh what may have changed.
    func willShow()
    /// The tab is hidden or the island closed: stop any polling.
    func didHide()
}

extension IslandContent {
    var firstResponder: NSResponder? { nil }
    func willShow() {}
    func didHide() {}
}

/// What the tabs keep between launches: the note, snippets and the
/// shelf, as small files in Application Support.
@MainActor
enum IslandStore {
    nonisolated static let folderName = "guBOX Notch"

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func load<Value: Decodable>(_ name: String, as type: Value.Type) -> Value? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<Value: Encodable>(_ value: Value, as name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    /// To the Trash rather than gone, so an old file can still be found.
    static func remove(_ name: String) {
        try? FileManager.default.trashItem(at: folder.appendingPathComponent(name), resultingItemURL: nil)
    }

    static func loadText(_ name: String) -> String {
        (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
    }

    static func saveText(_ text: String, as name: String) {
        try? text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
}
