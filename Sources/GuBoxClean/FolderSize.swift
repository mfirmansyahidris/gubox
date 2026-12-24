import Darwin
import Foundation

enum FolderSize {
    /// Space a file or folder takes on the disk. Follows no links and stays on its disk.
    static func bytes(of url: URL) -> UInt64 {
        guard let path = strdup(url.path) else { return 0 }
        defer { free(path) }
        var paths: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return 0 }
        defer { fts_close(tree) }
        var total: UInt64 = 0
        while let entry = fts_read(tree), !Task.isCancelled {
            switch Int32(entry.pointee.fts_info) {
            case FTS_F, FTS_SL, FTS_D, FTS_DEFAULT:
                total += UInt64(max(0, entry.pointee.fts_statp.pointee.st_blocks)) * 512
            default:
                break
            }
        }
        return total
    }
}
