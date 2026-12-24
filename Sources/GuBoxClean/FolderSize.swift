import Darwin
import Foundation

enum FolderSize {
    /// Space a file or folder takes on the disk. Follows no links and stays on its disk.
    static func bytes(of url: URL) -> UInt64 { measure(url).bytes }

    /// Also how much of it is in each file and folder directly inside. It stays out of the
    /// `closed` paths, of photo libraries if asked, and of a folder that is only in iCloud, as
    /// opening that would download it.
    static func measure(_ url: URL, closed: Set<String> = [], skipsPhotos: Bool = false) -> (bytes: UInt64, inside: [String: UInt64]) {
        guard let path = strdup(url.path) else { return (0, [:]) }
        defer { free(path) }
        var paths: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return (0, [:]) }
        defer { fts_close(tree) }
        var total: UInt64 = 0, inside: [String: UInt64] = [:]
        var child: (name: String, start: UInt64)?
        func finishChild() {
            if let child { inside[child.name] = total - child.start }
        }
        while let entry = fts_read(tree), !Task.isCancelled {
            let item = entry.pointee, kind = Int32(item.fts_info)
            guard kind != FTS_DP, let start = item.fts_path else { continue }
            func name() -> String { String(cString: start + Int(item.fts_pathlen) - Int(item.fts_namelen)) }
            if kind == FTS_D, item.fts_statp.pointee.st_flags & UserFiles.isInCloud != 0
                || (item.fts_level <= 2 && !closed.isEmpty && closed.contains(String(cString: start)))
                || (skipsPhotos && item.fts_namelen > 14 && name().hasSuffix(".photoslibrary")) {
                fts_set(tree, entry, FTS_SKIP)
                continue
            }
            if item.fts_level == 1 {
                finishChild()
                child = (name(), total)
            }
            switch kind {
            case FTS_F, FTS_SL, FTS_D, FTS_DEFAULT: total += UInt64(max(0, item.fts_statp.pointee.st_blocks)) * 512
            default: break
            }
        }
        finishChild()
        return (total, inside)
    }
}
