import Foundation

/// guBOX was called Lookout. The first time an app starts under the new name it copies
/// what Lookout saved: the settings, and the files in Application Support. Lookout's own
/// copies stay where they are.
public enum LookoutImport {
    private static let doneKey = "importedFromLookout"

    /// Call at launch, before anything reads a setting.
    public static func run() {
        copySettings(of: GuBoxProcess.dashboardID, to: GuBoxProcess.sharedDefaults)
        if let id = Bundle.main.bundleIdentifier, GuBoxFeature.allCases.contains(where: { $0.bundleID == id }) {
            copySettings(of: id, to: .standard)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        copyFolder("Lookout", to: "guBOX", in: support)
        copyFolder("Lookout Notch", to: "guBOX Notch", in: support)
    }

    private static func copySettings(of id: String, to defaults: UserDefaults) {
        guard !defaults.bool(forKey: doneKey),
              let old = UserDefaults.standard.persistentDomain(forName: id.replacingOccurrences(of: ".gubox", with: ".lookout"))
        else { return }
        copy(old, to: defaults)
    }

    /// Leaves out what macOS decides per app (permissions, login items): Lookout's answers
    /// don't hold for guBOX. A setting already made in guBOX wins.
    static func copy(_ old: [String: Any], to defaults: UserDefaults) {
        for (key, value) in old {
            guard !key.hasPrefix("permission."), !key.lowercased().hasSuffix("asked"),
                  !(key.hasPrefix("loginItem.") && key.hasSuffix(".status")) else { continue }
            // Menu bar positions are saved under the items' names.
            let key = key.replacingOccurrences(of: " lookout.", with: " gubox.")
            if defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: doneKey)
    }

    /// Copies next to the new name first, so another guBOX app starting at the same time
    /// never sees half a folder. Paths saved in the files follow to the new folder.
    static func copyFolder(_ oldName: String, to newName: String, in base: URL) {
        let files = FileManager.default
        let old = base.appendingPathComponent(oldName, isDirectory: true)
        let new = base.appendingPathComponent(newName, isDirectory: true)
        guard files.fileExists(atPath: old.path), !files.fileExists(atPath: new.path) else { return }
        let copy = base.appendingPathComponent(".\(newName) \(UUID().uuidString)", isDirectory: true)
        defer { try? files.removeItem(at: copy) }
        guard (try? files.copyItem(at: old, to: copy)) != nil else { return }
        for file in (try? files.contentsOfDirectory(at: copy, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "json" {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let moved = text.replacingOccurrences(of: "Application Support\\/\(oldName)\\/", with: "Application Support\\/\(newName)\\/")
            if moved != text { try? moved.write(to: file, atomically: true, encoding: .utf8) }
        }
        try? files.moveItem(at: copy, to: new)
    }
}
