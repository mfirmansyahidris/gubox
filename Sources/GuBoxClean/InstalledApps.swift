import AppKit
import CoreServices

/// The apps on this Mac, to tell whose a file is and whether its app is still here.
public struct InstalledApps: Sendable {
    public struct App: Sendable {
        public let id: String
        public let name: String
        public let url: URL?
        /// Other names its folders may have, in the form `BundleID.plain` gives.
        let words: Set<String>

        public init(id: String, name: String, url: URL? = nil, otherNames: [String] = []) {
            self.id = id.lowercased()
            self.name = name
            self.url = url
            // Short ones say too little, such as "Work" of "com.acme.Work".
            let last = id.split(separator: ".").last.map(String.init).flatMap { $0.count >= 5 ? [$0] : nil } ?? []
            words = Set(([name] + last + otherNames).map(BundleID.plain).filter { $0.count >= 3 && !BundleID.vague.contains($0) })
        }
    }

    let apps: [App]
    /// Who made the apps, and the tools without one that macOS starts by itself.
    private let makers: Set<String>
    /// Programs that macOS starts for everyone, and the IDs of system extensions.
    private let systemPrograms: [String]
    private let systemExtensions: [String]
    /// Looks for a maker's apps outside the usual folders.
    private let isElsewhere: @Sendable (String) -> Bool

    public init(apps: [App], tools: [String] = [], systemPrograms: [String] = [], systemExtensions: [String] = [], isElsewhere: @escaping @Sendable (String) -> Bool = { _ in false }) {
        self.apps = apps
        self.makers = Set((apps.map(\.id) + tools + systemExtensions).map(BundleID.maker))
        self.systemPrograms = systemPrograms
        self.systemExtensions = systemExtensions
        self.isElsewhere = isElsewhere
    }

    /// True only when nothing by the same maker is left, as apps share files with their helpers.
    func isGone(_ id: String) -> Bool {
        let maker = BundleID.maker(id)
        return !makers.contains(maker) && !isElsewhere(maker)
    }

    /// What can still go of what a scan found: not the files of an app that came back since.
    public func stillClean(_ groups: [CleanGroup]) -> [CleanItem] {
        groups.flatMap { group in group.kind == .leftovers ? group.items.filter { $0.owners.allSatisfy(isGone) } : group.items }
    }

    /// The app with this ID, or the one it is a part of ("com.app.helper" of "com.app").
    func owner(of id: String) -> App? {
        let id = id.lowercased()
        return apps.filter { id == $0.id || id.hasPrefix($0.id + ".") }.max { $0.id.count < $1.id.count }
    }

    /// macOS runs a part of it outside the app, which only the app's own uninstaller takes away.
    func hasSystemParts(_ app: App) -> Bool {
        guard let path = app.url?.path else { return false }
        return systemPrograms.contains { $0.hasPrefix(path + "/") } || systemExtensions.contains { owner(of: $0)?.id == app.id }
    }

    func named(_ name: String) -> [App] {
        let word = BundleID.plain(name)
        return apps.filter { $0.words.contains(word) }
    }

    /// The apps of a maker, by the name in the middle of their IDs ("google").
    func made(by name: String) -> [App] {
        let word = BundleID.plain(name)
        return word.count < 3 ? [] : apps.filter { BundleID.plain(BundleID.makerName($0.id)) == word }
    }
}

// MARK: - Reading this Mac

extension InstalledApps {
    public static func onThisMac() -> InstalledApps {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var apps: [App] = []
        for folder in [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")] {
            collect(in: folder, depth: 3, into: &apps)
        }
        if let own = Bundle.main.bundleIdentifier { apps.append(App(id: own, name: "guBOX")) }

        // Tools without an app, by what macOS starts for them and the plug-ins they add.
        var tools: [String] = [], programs: [String] = []
        for library in [URL(fileURLWithPath: "/Library"), home.appendingPathComponent("Library")] {
            for folder in ["LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools"] {
                tools += names(in: library.appendingPathComponent(folder)).map { $0.replacingOccurrences(of: ".plist", with: "") }
            }
            for folder in ["Input Methods", "PreferencePanes", "Screen Savers", "QuickLook", "Audio/Plug-Ins/HAL",
                           "Audio/Plug-Ins/Components", "Audio/Plug-Ins/VST3"] {
                let folder = library.appendingPathComponent(folder)
                tools += names(in: folder).compactMap { info(of: folder.appendingPathComponent($0))?["CFBundleIdentifier"] as? String }
            }
        }
        for folder in ["LaunchAgents", "LaunchDaemons"].map({ URL(fileURLWithPath: "/Library").appendingPathComponent($0) }) {
            for name in names(in: folder) {
                let job = NSDictionary(contentsOf: folder.appendingPathComponent(name))
                programs += [job?["Program"] as? String].compactMap { $0 } + (job?["ProgramArguments"] as? [String] ?? []).prefix(1)
            }
        }
        let extensions = URL(fileURLWithPath: "/Library/SystemExtensions")
        let extensionIDs = names(in: extensions).flatMap { names(in: extensions.appendingPathComponent($0)) }
            .filter { $0.hasSuffix(".systemextension") }.map { ($0 as NSString).deletingPathExtension }

        // With Spotlight off, an app in another folder would look deleted. Then none is gone.
        let hasSpotlight = apps.filter { $0.url != nil && BundleID.isValid($0.id) }.prefix(10).contains { spotlightKnows(BundleID.maker($0.id)) }

        return InstalledApps(apps: apps, tools: tools.filter { BundleID.isValid($0) }, systemPrograms: programs,
                             systemExtensions: extensionIDs, isElsewhere: { !hasSpotlight || spotlightKnows($0) })
    }

    private static func collect(in folder: URL, depth: Int, into apps: inout [App]) {
        for name in names(in: folder) {
            let url = folder.appendingPathComponent(name)
            if name.hasSuffix(".app") {
                let info = info(of: url)
                let file = String(name.dropLast(4))
                // An app without a readable ID still counts, by its name.
                let id = info?["CFBundleIdentifier"] as? String ?? file
                let other = ["CFBundleName", "CFBundleDisplayName", "CFBundleExecutable"].compactMap { info?[$0] as? String }
                apps.append(App(id: id, name: file, url: url, otherNames: other))
            } else if depth > 1, !name.contains("."), (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                collect(in: url, depth: depth - 1, into: &apps)
            }
        }
    }

    /// An app by this maker on any disk Spotlight or macOS knows. One in the Trash is gone.
    private static let spotlightKnows: @Sendable (String) -> Bool = { maker in
        let safe = maker.filter { $0.isLetter || $0.isNumber || "._-".contains($0) }
        let text = "kMDItemContentType == 'com.apple.application-bundle' && kMDItemCFBundleIdentifier == '\(safe).*'c"
        guard let query = MDQueryCreate(kCFAllocatorDefault, text as CFString, nil, nil),
              MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return true }
        for index in 0..<MDQueryGetResultCount(query) {
            guard let result = MDQueryGetResultAtIndex(query, index) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(result).takeUnretainedValue()
            let path = MDItemCopyAttribute(item, kMDItemPath) as? String ?? ""
            if !path.contains("/.Trash") { return true }
        }
        return false
    }

    private static func names(in folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    private static func info(of bundle: URL) -> [String: Any]? {
        let candidates = ["Contents/Info.plist", "Info.plist"].map(bundle.appendingPathComponent)
        return candidates.lazy.compactMap { NSDictionary(contentsOf: $0) as? [String: Any] }.first
    }
}
