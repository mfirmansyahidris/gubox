import Foundation
import NetFS

/// The drive in Finder: macOS's own WebDAV client, connected to a `DriveServer`.
enum FinderDrive {
    /// Returns where it is, under /Volumes. macOS makes that folder itself, without a password.
    static func show(_ server: DriveServer) throws -> String {
        let open: NSMutableDictionary = [kNAUIOptionKey: kNAUIOptionNoUI]
        let mount: NSMutableDictionary = [kNetFSSoftMountKey: true]
        var places: Unmanaged<CFArray>?
        let result = NetFSMountURLSync(server.url as CFURL, nil, DriveServer.user as CFString, server.password as CFString,
                                       open as CFMutableDictionary, mount as CFMutableDictionary, &places)
        let place = (places?.takeRetainedValue() as? [String])?.first
        guard result == 0, let place else { throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EIO) }
        return place
    }

    /// `force` when the phone is gone. Otherwise it stays while a file on it is open.
    static func remove(_ place: String, force: Bool) -> Bool {
        unmount(place, force ? MNT_FORCE : 0) == 0 || errno == EINVAL || errno == ENOENT
    }

    /// What a helper that stopped halfway left in Finder. Its server is gone, so it can't work any more.
    static func removeLeftover(_ place: String) {
        if isShown(place, from: "http://127.0.0.1:") { _ = remove(place, force: true) }
    }

    /// Whether the drive at `place` comes from an address that starts like this. Read from what
    /// macOS remembers, so that a server that is gone doesn't hold it up.
    static func isShown(_ place: String, from source: String) -> Bool {
        var drives: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&drives, MNT_NOWAIT)
        defer { free(drives) }
        guard count > 0, let drives else { return false }
        func text<T>(_ value: T) -> String { withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
        return (0..<Int(count)).contains { text(drives[$0].f_mntonname) == place && text(drives[$0].f_mntfromname).hasPrefix(source) }
    }
}
