import Foundation
import GuBoxKit

/// Where files go that didn't reach the phone.
struct KeptFiles {
    /// The first one that takes the file. macOS lets the user close Downloads to an app.
    var folders = [URL.homeDirectory.appending(path: "Downloads"), URL.homeDirectory].map { $0.appending(path: AndroidUnsent.folderName) }

    /// Moves the file there. Nil when there is no room.
    func keep(_ file: URL, as name: String) -> URL? {
        for folder in folders {
            guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
                  let place = Self.move(file, to: folder, as: name) else { continue }
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: place.path)
            return folder
        }
        return nil
    }

    /// Under its own name, or "name 2" when that is taken.
    static func move(_ file: URL, to folder: URL, as name: String) -> URL? {
        let own = URL(fileURLWithPath: name), kind = own.pathExtension
        for number in 1..<10_000 {
            let place = folder.appendingPathComponent(
                number == 1 ? name : "\(own.deletingPathExtension().lastPathComponent) \(number)" + (kind.isEmpty ? "" : ".\(kind)"))
            do {
                try FileManager.default.moveItem(at: file, to: place)
                return place
            } catch CocoaError.fileWriteFileExists {
                continue
            } catch { return nil }
        }
        return nil
    }
}
