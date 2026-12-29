import AppKit
import GuBoxClean
import GuBoxCore
import GuBoxKit

/// What the server does its work with; tests put in their own.
public struct AgentAbilities: Sendable {
    /// The tools that are switched on and there.
    var offered: @Sendable () -> Set<AgentTool>
    /// Asks the Notch, or the dashboard, for at most so many seconds.
    var ask: @Sendable (AgentRequest, Int) async -> AgentReply?
    var figures: @Sendable () async -> String
    var diskUsage: @Sendable (_ folder: String?) async throws -> String
    var cleanable: @Sendable () async -> String

    public static let thisMac = Self(
        offered: {
            let hasNotch = GuBoxFeature.island.isInstalled
            return Set(AgentTool.allCases.filter { $0.isOffered(hasNotch: hasNotch) })
        },
        ask: { request, seconds in
            await AgentClient.ask(request, at: request.tool.needsNotch ? AgentSocket.notch : AgentSocket.dashboard, seconds: seconds)
        },
        figures: MacFigures.text,
        diskUsage: { try await DiskFigures.usage(of: $0) },
        cleanable: DiskFigures.cleanable
    )
}

func size(_ bytes: UInt64, _ style: ByteCountFormatStyle.Style = .file) -> String {
    Int64(clamping: bytes).formatted(.byteCount(style: style).locale(Locale(identifier: "en_US")))
}

private func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }

enum MacFigures {
    static func text() async -> String {
        let cpu = CPUReader(), apps = AppUsageReader()
        // Both count from their first read to the next.
        _ = cpu.read()
        _ = await apps.read()
        try? await Task.sleep(for: .seconds(1.5))
        let usage = await apps.read() ?? []
        let mac = SystemInfoReader.read()
        var lines = ["Mac: \(mac.chip), \(size(mac.physicalMemory, .memory)) memory, macOS \(mac.osVersion)"]
        if let cpu = cpu.read() { lines.append("CPU: \(percent(cpu.total)) in use") }
        if let memory = MemoryReader().read() {
            lines.append("Memory: \(size(memory.used, .memory)) of \(size(memory.total, .memory)) in use, swap \(size(memory.swapUsed, .memory))")
        }
        if let disk = DiskReader().read() {
            lines.append("Disk: \(size(disk.availableCapacity)) free of \(size(disk.totalCapacity))")
        }
        if let battery = BatteryReader.read() {
            let state = battery.isCharged ? "charged" : battery.isCharging ? "charging" : battery.onPower ? "on power, not charging" : "on battery"
            let left = battery.minutesLeft.map { ", \($0) minutes \(battery.isCharging ? "until full" : "left")" } ?? ""
            let health = BatteryReader.readHealth().map { ", health \(percent($0.capacity)) after \($0.cycles) cycles" } ?? ""
            lines.append("Battery: \(percent(battery.level)), \(state)\(left)\(health)")
        }
        let temperatures = TemperatureReader().read(Set(TemperatureSensor.allCases))
        let shown = TemperatureSensor.allCases.compactMap { sensor in temperatures[sensor].map { "\(sensor.rawValue) \(Int($0.rounded())) °C" } }
        if !shown.isEmpty { lines.append("Temperature: " + shown.joined(separator: ", ")) }
        lines += ["", "Most CPU (share of all cores):"] + usage.sorted { $0.cpu > $1.cpu }.prefix(6).map {
            "- \($0.name): \(($0.cpu * 100).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US"))))%"
        }
        lines += ["", "Most memory:"] + usage.sorted { $0.memory > $1.memory }.prefix(6).map { "- \($0.name): \(size($0.memory, .memory))" }
        return lines.joined(separator: "\n")
    }
}

enum DiskFigures {
    static func usage(of folder: String?, home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> String {
        var place = DiskMap.Place.mac
        if let folder {
            let path = (folder as NSString).expandingTildeInPath
            var isFolder: ObjCBool = false
            guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else {
                throw CallError(text: "There is no folder at \(folder). Give an absolute path.")
            }
            place = .folder(URL(fileURLWithPath: path))
        }
        let readsAll = FullDiskAccess.isOn
        let map = DiskMap(home: home, readsProtected: readsAll)
        var entries: [MapEntry] = []
        for entry in map.entries(in: place) {
            try Task.checkCancellation()
            entries.append(await Task.detached(priority: .utility) { map.measured(entry) }.value)
        }
        let lines = DiskMap.sorted(entries).map { entry in
            let name = switch entry.kind {
            case .folder: (entry.url?.path ?? entry.name) + "/"
            case .file: entry.url?.path ?? entry.name
            case .hidden: "Hidden folders of the home folder"
            case .smaller(let count): "\(count) smaller ones"
            }
            return "- \(size(entry.bytes ?? 0)): \(name)"
        }
        let total = entries.reduce(0) { $0 + ($1.bytes ?? 0) }
        // Protected folders are only in the library of the home folder.
        let library = home.path + "/Library"
        let hasProtected = switch place {
        case .folder(let url): library.hasPrefix(url.path) || url.path.hasPrefix(library)
        default: true
        }
        return (["\(size(total)) in \(folder ?? "the home folder, apps and libraries"):"] + (lines.isEmpty ? ["Nothing"] : lines) + note(readsAll || !hasProtected)).joined(separator: "\n")
    }

    static func cleanable() async -> String {
        let readsAll = FullDiskAccess.isOn
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let groups = await Task.detached(priority: .utility) {
            CleanScanner(library: library, apps: .onThisMac(), running: running, readsProtected: readsAll).scan()
        }.value
        let lines = groups.filter { !$0.items.isEmpty }.flatMap { group in
            ["", "\(group.kind.rawValue): \(size(group.bytes))"]
                + group.items.sorted { $0.bytes > $1.bytes }.prefix(10).map { "- \($0.name): \(size($0.bytes))" }
                + (group.items.count > 10 ? ["- and \(group.items.count - 10) smaller ones"] : [])
        }
        let total = groups.reduce(0) { $0 + $1.bytes }
        return (["\(size(total)) that the user can move to the Trash on guBOX's Cleaner page. Apps that are open are left out."]
            + lines + note(readsAll)).joined(separator: "\n")
    }

    private static func note(_ readsAll: Bool) -> [String] {
        readsAll ? [] : ["", "Left out: folders that macOS protects, such as Mail and Photos."]
    }
}
