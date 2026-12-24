import Foundation

/// What opens or runs by itself: one app with all its parts.
public struct StartupItem: Identifiable, Sendable, Equatable {
    public enum Group: String, CaseIterable, Sendable {
        /// Its app is gone.
        case left
        case apps
        /// Runs for every user, which only an administrator may change.
        case everyone
    }

    public enum Kind: String, Sendable {
        case login, background, schedule
    }

    public let name: String
    public let group: Group
    public internal(set) var kind: Kind
    /// What macOS calls its parts.
    public internal(set) var labels: [String]
    public internal(set) var isRunning: Bool
    public internal(set) var isOn: Bool

    public var id: String { group.rawValue + "/" + name }
}

/// Reads what macOS starts by itself, and switches it on or off for this user. macOS has no
/// other way to ask than its own tool, `launchctl`, so anything it does not say is left out.
public struct StartupScanner: Sendable {
    /// Runs `launchctl`. The tests have one of their own.
    public typealias Tool = @Sendable ([String]) -> (status: Int32, text: String)

    private let home: URL
    private let root: URL
    private let apps: InstalledApps
    private let own: String
    private let domain: String
    private let tool: Tool

    /// `own` is guBOX's bundle ID: Settings has a switch for it.
    public init(home: URL, root: URL = URL(fileURLWithPath: "/"), apps: InstalledApps, own: String, user: uid_t = getuid(), tool: @escaping Tool = StartupScanner.launchctl) {
        self.home = home
        self.root = root
        self.apps = apps
        self.own = own.lowercased()
        self.domain = "gui/\(user)"
        self.tool = tool
    }

    // MARK: - Reading

    /// `names` are those of items that were switched off here: macOS then forgets whose they are.
    public func scan(names: [String: String] = [:]) -> [StartupItem] {
        let loaded = Self.services(in: tool(["print", domain]).text)
        let off = Self.off(in: tool(["print-disabled", domain]).text)
        var items: [String: StartupItem] = [:]
        var known: Set<String> = []

        func add(_ label: String, _ name: String, _ group: StartupItem.Group, _ kind: StartupItem.Kind) {
            known.insert(label)
            let part = StartupItem(name: name, group: group, kind: kind, labels: [label], isRunning: loaded[label] ?? false, isOn: !off.contains(label))
            guard var item = items[part.id] else { items[part.id] = part; return }
            item.labels.append(label)
            item.isRunning = item.isRunning || part.isRunning
            item.isOn = item.isOn || part.isOn
            if item.kind == .schedule { item.kind = kind }
            items[part.id] = item
        }

        for job in jobs(in: home.appendingPathComponent("Library/LaunchAgents")) where !isSkipped(job.label) {
            let isThere = !job.program.hasPrefix("/") || FileManager.default.fileExists(atPath: job.program)
            add(job.label, name(of: job.label, program: job.program), isThere ? .apps : .left, job.kind)
        }
        for folder in ["Library/LaunchAgents", "Library/LaunchDaemons"] {
            for job in jobs(in: root.appendingPathComponent(folder)) where !isSkipped(job.label) {
                add(job.label, name(of: job.label, program: job.program), .everyone, job.kind)
            }
        }
        // Apps can also ask macOS to start a part of them, without a file to see.
        for label in loaded.keys.sorted() where !known.contains(label) && !isSkipped(label) && !label.hasPrefix("application.") {
            let text = tool(["print", domain + "/" + label]).text
            guard Self.value("managed_by", in: text) == "com.apple.xpc.ServiceManagement",
                  let parent = Self.value("parent bundle identifier", in: text), !isSkipped(parent) else { continue }
            let isAgent = Self.value("program identifier", in: text)?.hasPrefix("Contents/Library/LaunchAgents/") == true
            let app = apps.owner(of: parent)
            add(label, app?.name ?? BundleID.appName(parent), app == nil && apps.isGone(parent) ? .left : .apps, isAgent ? .background : .login)
        }
        for label in off.sorted() where !known.contains(label) && !isSkipped(label) {
            guard let name = names[label] else { continue }
            add(label, name, .apps, .login)
        }
        return items.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Switching

    /// Applies from the next login. What runs now goes on, and nothing is deleted. False when
    /// macOS did not take it.
    public func set(_ item: StartupItem, isOn: Bool) -> Bool {
        guard item.group != .everyone else { return false }
        for label in item.labels {
            guard tool([isOn ? "enable" : "disable", domain + "/" + label]).status == 0 else { return false }
        }
        let off = Self.off(in: tool(["print-disabled", domain]).text)
        return item.labels.allSatisfy { off.contains($0) != isOn }
    }

    // MARK: - Names

    private func isSkipped(_ label: String) -> Bool {
        let label = label.lowercased()
        return BundleID.isApple(label) || label == own || label.hasPrefix(own + ".")
    }

    private func name(of label: String, program: String) -> String {
        if let app = apps.apps.first(where: { app in app.url.map { program.hasPrefix($0.path + "/") } ?? false }) ?? apps.owner(of: label) { return app.name }
        let made = apps.apps.filter { BundleID.maker($0.id) == BundleID.maker(label) }
        if made.count == 1 { return made[0].name }
        // The outermost app in the path, such as "Microsoft AutoUpdate".
        if let part = program.split(separator: "/").first(where: { $0.hasSuffix(".app") }) { return String(part.dropLast(4)) }
        let maker = BundleID.makerName(label)
        return maker.prefix(1).uppercased() + maker.dropFirst()
    }

    // MARK: - What macOS says

    private struct Job {
        let label: String
        let program: String
        let kind: StartupItem.Kind
    }

    private func jobs(in folder: URL) -> [Job] {
        Files.plain(in: folder).compactMap { url in
            guard url.pathExtension == "plist", let job = NSDictionary(contentsOf: url), let label = job["Label"] as? String, !label.isEmpty else { return nil }
            let program = job["Program"] as? String ?? (job["ProgramArguments"] as? [String])?.first ?? ""
            let isTimed = job["StartInterval"] != nil || job["StartCalendarInterval"] != nil
            let stays = (job["KeepAlive"] as? Bool ?? (job["KeepAlive"] != nil))
            return Job(label: label, program: program, kind: stays ? .background : isTimed ? .schedule : job["RunAtLoad"] as? Bool == true ? .login : .background)
        }
    }

    /// The loaded services, and whether each is running: "  4242  (pe)  com.app.helper".
    static func services(in text: String) -> [String: Bool] {
        var found: [String: Bool] = [:]
        var isInside = false
        for line in text.split(separator: "\n") {
            if line == "\tservices = {" { isInside = true; continue }
            guard isInside else { continue }
            if line == "\t}" { break }
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count == 3 else { continue }
            found[String(parts[2])] = Int(parts[0]).map { $0 > 0 } ?? false
        }
        return found
    }

    /// The labels that are switched off: "com.app.helper" => disabled. Before macOS 13: true.
    static func off(in text: String) -> Set<String> {
        Set(text.split(separator: "\n").compactMap { line in
            let parts = line.components(separatedBy: "\" => ")
            guard parts.count == 2, ["disabled", "true"].contains(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            return parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "\t \""))
        })
    }

    static func value(_ key: String, in text: String) -> String? {
        text.split(separator: "\n").lazy.map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix(key + " = ") }.map { String($0.dropFirst(key.count + 3)) }
    }

    public static let launchctl: Tool = { arguments in
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return (-1, "") }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
