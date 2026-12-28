import Darwin
import Foundation

/// A file the user made or downloaded.
public struct UserFile: Identifiable, Sendable, Equatable {
    public let url: URL
    /// The space it takes on the disk.
    public let bytes: UInt64
    /// When it was last opened or changed.
    public let lastUsed: Date
    let created: Date
    /// How much it holds, and what tells whether it is still the same file.
    let size: Int64
    let inode: UInt64
    let changed: Double

    /// When it was downloaded, copied here or changed.
    var lastPlaced: Date { max(created, Date(timeIntervalSince1970: changed)) }

    public var id: String { url.path }
    public var name: String { url.lastPathComponent }

    init(url: URL, info: stat) {
        self.url = url
        bytes = UInt64(max(0, info.st_blocks)) * 512
        size = info.st_size
        inode = info.st_ino
        changed = Self.seconds(info.st_mtimespec)
        created = Date(timeIntervalSince1970: Self.seconds(info.st_birthtimespec))
        lastUsed = Date(timeIntervalSince1970: max(changed, Self.seconds(info.st_atimespec), Self.seconds(info.st_birthtimespec)))
    }

    /// False when it was changed, replaced or moved since it was found.
    public var isUnchanged: Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_ino == inode && info.st_size == size && Self.seconds(info.st_mtimespec) == changed
    }

    private static func seconds(_ time: timespec) -> Double { Double(time.tv_sec) + Double(time.tv_nsec) / 1e9 }
}

/// Goes through the folders where people keep their files. It only reads names, dates and
/// sizes, and stays out of the Library, hidden folders and packages such as a photo library.
public struct UserFiles: Sendable {
    public struct Found: Sendable, Equatable {
        public var files: [UserFile] = []
        /// Names of folders that macOS did not let guBOX read.
        public var unread: [String] = []
    }

    static let folders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public"]

    private let home: URL

    public init(home: URL) { self.home = home }

    /// The largest first. With `skipsProjects` also not the folders of code, where a file may
    /// be there twice for a reason. `sizes` leaves out files of any other size.
    public func scan(in folders: [String]? = nil, atLeast minimum: Int64, sizes: Set<Int64>? = nil, skipsProjects: Bool = false, where isWanted: (String) -> Bool = { _ in true }) -> Found {
        var found = Found()
        var links: Set<UInt64> = []
        for folder in folders ?? Self.folders {
            let url = home.appendingPathComponent(folder)
            guard Files.isPlain(url) else { continue }
            let isRead = walk(url, skipsProjects: skipsProjects) { path, name, info in
                guard info.st_size >= minimum, sizes?.contains(info.st_size) ?? true, info.st_flags & Self.isInCloud == 0, isWanted(name()) else { return }
                // A second name of the same file takes no space.
                guard info.st_nlink == 1 || links.insert(info.st_ino).inserted else { return }
                found.files.append(UserFile(url: URL(fileURLWithPath: path()), info: info))
            }
            if !isRead { found.unread.append(folder) }
        }
        found.files.sort { ($1.bytes, $0.id) < ($0.bytes, $1.id) }
        return found
    }

    /// Only its name is on this Mac. Opening it would download it.
    static let isInCloud: UInt32 = 0x4000_0000

    private func walk(_ folder: URL, skipsProjects: Bool, _ file: (_ path: () -> String, _ name: () -> String, stat) -> Void) -> Bool {
        guard let root = strdup(folder.path) else { return false }
        defer { free(root) }
        var paths: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return false }
        defer { fts_close(tree) }
        while let entry = fts_read(tree), !Task.isCancelled {
            let item = entry.pointee
            guard let start = item.fts_path else { continue }
            let last = start + Int(item.fts_pathlen) - Int(item.fts_namelen)
            let isHidden = item.fts_level > 0 && last.pointee == 46 // "."
            switch Int32(item.fts_info) {
            case FTS_DNR where item.fts_level == 0:
                return false
            case FTS_D where item.fts_level > 0:
                if isHidden || item.fts_statp.pointee.st_flags & Self.isInCloud != 0
                    || isClosed(String(cString: start), String(cString: last), skipsProjects: skipsProjects) { fts_set(tree, entry, FTS_SKIP) }
            case FTS_F where !isHidden:
                file({ String(cString: start) }, { String(cString: last) }, item.fts_statp.pointee)
            default:
                break
            }
        }
        return true
    }

    // MARK: - Folders to stay out of

    private static let packages: Set<String> = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band", "bundle", "framework",
        "xcodeproj", "xcworkspace", "xcassets", "sparsebundle", "pvm", "utm", "vmwarevm"
    ]
    /// Made again by a tool, or part of what it needs.
    static let builds: Set<String> = ["node_modules", "Pods", "DerivedData", "venv", "__pycache__"]
    private static let projectBuilds: Set<String> = ["build", "dist", "target", "vendor"]
    private static let projectFiles = [
        ".git", ".hg", ".svn", "package.json", "Package.swift", "pubspec.yaml", "Cargo.toml", "go.mod", "pom.xml", "build.gradle",
        "build.gradle.kts", "composer.json", "pyproject.toml", "requirements.txt", "Gemfile", "CMakeLists.txt", "Makefile", "project.godot"
    ]

    private func isClosed(_ path: String, _ name: String, skipsProjects: Bool) -> Bool {
        if Self.builds.contains(name) { return true }
        if Self.projectBuilds.contains(name), Self.isProject((path as NSString).deletingLastPathComponent) { return true }
        if skipsProjects, Self.isProject(path) { return true }
        guard name.contains(".") else { return false }
        let ending = (name as NSString).pathExtension.lowercased()
        guard !ending.isEmpty, !ending.contains(" ") else { return false }
        return Self.packages.contains(ending) || (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
    }

    private static func isProject(_ path: String) -> Bool {
        projectFiles.contains { access(path + "/" + $0, F_OK) == 0 }
    }
}
