import AppKit
import LookoutKit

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
    nonisolated static let folderName = "Lookout Notch"

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Lookout Notch was called Lookout Island: its folder moves to the new name once,
    /// and the shelf's saved paths into it are rewritten to match.
    static func moveOldFolder() {
        let files = FileManager.default
        let base = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = base.appendingPathComponent("Lookout Island", isDirectory: true)
        let new = base.appendingPathComponent(folderName, isDirectory: true)
        guard files.fileExists(atPath: old.path), !files.fileExists(atPath: new.path),
              (try? files.moveItem(at: old, to: new)) != nil else { return }
        let saved = (try? files.contentsOfDirectory(at: new, includingPropertiesForKeys: nil)) ?? []
        for file in saved where file.pathExtension == "json" {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let moved = text
                .replacingOccurrences(of: "Lookout%20Island", with: "Lookout%20Notch")
                .replacingOccurrences(of: "Lookout Island", with: "Lookout Notch")
            if moved != text { try? moved.write(to: file, atomically: true, encoding: .utf8) }
        }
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
