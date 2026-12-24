import CryptoKit
import Darwin
import Foundation

/// Files that hold exactly the same.
public struct DuplicateGroup: Identifiable, Sendable, Equatable {
    /// This one stays.
    public let kept: UserFile
    public let copies: [UserFile]

    public var id: String { kept.id }

    /// The ticked copies that can go: only while the one that stays is still there, as it was.
    public func removable(_ selection: Set<String>) -> [UserFile] {
        kept.isUnchanged ? copies.filter { selection.contains($0.id) && $0.isUnchanged } : []
    }
}

public enum Duplicates {
    /// Smaller ones are not worth a look.
    public static let minimum: Int64 = 1_000_000

    /// By size first, then by both ends, and only what is still alike is read as a whole. The
    /// group that frees the most comes first.
    public static func find(in files: [UserFile]) -> [DuplicateGroup] {
        // Reading must not make a file look as if someone opened it.
        setiopolicy_np(IOPOL_TYPE_VFS_ATIME_UPDATES, IOPOL_SCOPE_THREAD, IOPOL_ATIME_UPDATES_OFF)
        defer { setiopolicy_np(IOPOL_TYPE_VFS_ATIME_UPDATES, IOPOL_SCOPE_THREAD, IOPOL_ATIME_UPDATES_DEFAULT) }
        let alike = split([files.filter { $0.size > 0 }]) { $0.size }
        let same = split(split(alike) { digest(of: $0, whole: false) }) { digest(of: $0, whole: true) }
        guard !Task.isCancelled else { return [] }
        return same.map { group in
            let sorted = group.sorted { rank($0) < rank($1) }
            return DuplicateGroup(kept: sorted[0], copies: Array(sorted.dropFirst()))
        }
        .sorted { (freed($1), $0.id) < (freed($0), $1.id) }
    }

    private static func freed(_ group: DuplicateGroup) -> UInt64 { group.copies.reduce(0) { $0 + $1.bytes } }

    /// The one outside Downloads and the desktop stays, then the oldest, then the shortest name.
    private static func rank(_ file: UserFile) -> (Int, Date, Int, String) {
        let parts = file.url.pathComponents
        return (parts.contains("Downloads") ? 2 : parts.contains("Desktop") ? 1 : 0, file.created, file.id.count, file.id)
    }

    private static func split<Key: Hashable>(_ groups: [[UserFile]], by key: (UserFile) -> Key?) -> [[UserFile]] {
        groups.flatMap { group -> [[UserFile]] in
            var found: [Key: [UserFile]] = [:]
            for file in group {
                guard !Task.isCancelled else { return [] }
                if let key = key(file) { found[key, default: []].append(file) }
            }
            return found.values.filter { $0.count > 1 }
        }
    }

    private static let end = 65_536
    private static let step = 1 << 20

    /// Nil when it cannot be read as a whole, so that it is never taken for a copy.
    private static func digest(of file: UserFile, whole: Bool) -> SHA256.Digest? {
        let descriptor = open(file.url.path, O_RDONLY | O_NOFOLLOW)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        // Big files would push everything else out of memory.
        _ = fcntl(descriptor, F_NOCACHE, 1)
        var hash = SHA256()
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: whole ? step : end, alignment: 16_384)
        defer { buffer.deallocate() }
        func add(at offset: Int64) -> Int64? {
            let count = pread(descriptor, buffer.baseAddress, buffer.count, offset)
            guard count >= 0 else { return nil }
            hash.update(bufferPointer: UnsafeRawBufferPointer(rebasing: buffer[0..<count]))
            return Int64(count)
        }
        if whole {
            var read: Int64 = 0
            while read < file.size {
                guard !Task.isCancelled, let count = add(at: read), count > 0 else { return nil }
                read += count
            }
        } else {
            guard add(at: 0) != nil, add(at: max(0, file.size - Int64(end))) != nil else { return nil }
        }
        return hash.finalize()
    }
}
