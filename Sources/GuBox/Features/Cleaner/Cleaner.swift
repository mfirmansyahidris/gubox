import AppKit
import GuBoxClean
import GuBoxKit
import Observation

/// The Cleaner page. It works only while the page is used, and keeps what it found while the
/// window is open.
@MainActor
@Observable
final class Cleaner {
    let trash = TrashedFiles()
    let startup = StartupList()
    let largeFiles = LargeFiles()
    let duplicates = DuplicateFiles()
    let map = DiskMapModel()
    let trashReview = TrashReviewModel()
    private(set) var phase: Phase = .start
    private(set) var groups: [CleanGroup] = []
    /// Paths of the files to move in Clean up. Nothing is ticked until the user does it.
    var chosen: Set<String> = []
    private(set) var apps: [RemovableApp] = []
    private(set) var appPhase: AppPhase = .start
    /// Changes when the apps have to be read again.
    private(set) var appRound = 0

    enum Phase: Equatable {
        case start, scanning, found, moving
        case moved(bytes: UInt64, failed: [String])
    }

    enum AppPhase: Equatable {
        case start, measuring, ready
        case removing(id: String)
    }

    // MARK: - Clean up

    var isBusy: Bool { phase == .scanning || phase == .moving }
    var foundBytes: UInt64 { groups.reduce(0) { $0 + $1.bytes } }
    var selectedBytes: UInt64 { chosenGroups.reduce(0) { $0 + $1.bytes } }
    /// Only the ticked files, by kind.
    var chosenGroups: [CleanGroup] { groups.map { $0.keeping(chosen) }.filter { !$0.items.isEmpty } }

    var status: String {
        switch phase {
        case .start: L10n.Cleaner.intro
        case .scanning: L10n.Cleaner.scanning
        case .found: L10n.Cleaner.found(Formatters.storage(foundBytes))
        case .moving: L10n.Cleaner.moving
        case .moved(let bytes, _): L10n.Cleaner.moved(Formatters.storage(bytes))
        }
    }

    func group(_ kind: CleanKind) -> CleanGroup? { groups.first { $0.kind == kind } }

    func scan() async {
        guard !isBusy else { return }
        phase = .scanning
        chosen = []
        groups = await find()
        phase = .found
    }

    func moveToTrash() async {
        guard !isBusy, !trash.isWorking, selectedBytes > 0 else { return }
        phase = .moving
        let groups = chosenGroups
        chosen = []
        let kinds = groups.map { L10n.Cleaner.title($0.kind.rawValue) }
        let items = await Task.detached(priority: .utility) { InstalledApps.onThisMac().stillClean(groups) }.value
        let outcome = await trash.remove(items, name: L10n.Cleaner.list(kinds))
        self.groups = await find()
        forgetApps()
        map.forget()
        phase = .moved(bytes: outcome.removal?.bytes ?? 0, failed: outcome.failed)
    }

    private func find() async -> [CleanGroup] {
        let running = Self.running, readsProtected = Self.hasFullDiskAccess
        return await Task.detached(priority: .utility) {
            CleanScanner(library: Self.library, apps: .onThisMac(), running: running, readsProtected: readsProtected).scan()
        }.value
    }

    // MARK: - Uninstall

    /// Lists the apps at once, by name, then measures them one by one. The largest come first
    /// when all are measured. Stops when the page goes away, and goes on when it is back.
    func loadApps() async {
        guard appPhase == .start || appPhase == .measuring else { return }
        let readsProtected = Self.hasFullDiskAccess, own = GuBoxProcess.dashboardID
        let scanner = await Task.detached(priority: .utility) {
            AppScanner(library: Self.library, apps: .onThisMac(), own: own, readsProtected: readsProtected)
        }.value
        if appPhase == .start {
            apps = await Task.detached(priority: .utility) { scanner.list() }.value
            appPhase = .measuring
        }
        for app in apps where !app.isMeasured {
            let measuring = Task.detached(priority: .utility) { scanner.measured(app) }
            let measured = await withTaskCancellationHandler { await measuring.value } onCancel: { measuring.cancel() }
            guard !Task.isCancelled, appPhase == .measuring else { return }
            if let index = apps.firstIndex(where: { $0.app == app.app }) { apps[index] = measured }
        }
        guard !Task.isCancelled, appPhase == .measuring else { return }
        apps.sort { $0.bytes > $1.bytes }
        appPhase = .ready
    }

    /// `kept` are the paths of the app's files that stay.
    func uninstall(_ app: RemovableApp, keeping kept: Set<String>) async {
        guard appPhase == .ready, !isBusy, !trash.isWorking, !app.hasSystemParts, !app.isOpen(Self.running) else { return }
        appPhase = .removing(id: app.app.id)
        let files = app.item.keeping(Set(app.files.map(\.id)).subtracting(kept))
        let outcome = await trash.remove(files.map { [$0] } ?? [], app: app.app.url, name: app.name, saysWhatStayed: true)
        if outcome.removal != nil {
            apps.removeAll { $0.app == app.app }
            forgetScan()
            map.forget()
        }
        appPhase = .ready
    }

    // MARK: - The user's files

    /// Leaves out a file that changed since it was found.
    func moveFiles(_ files: [UserFile], check: ([UserFile]) -> [UserFile]) async {
        guard !isBusy, !trash.isWorking, !files.isEmpty else { return }
        let items = check(files).filter(\.isUnchanged).map { CleanItem($0) }
        _ = await trash.remove(items, name: files.count == 1 ? files[0].name : L10n.Cleaner.fileCount(files.count), saysWhatStayed: true)
        map.forget()
    }

    // MARK: - The Trash

    /// Deletes these for good.
    func erase(_ items: [TrashItem]) async {
        guard !isBusy, !trash.isWorking, !items.isEmpty else { return }
        await trash.erase(items)
        map.forget()
        trashReview.reload()
    }

    func erase(_ removal: Removal) async {
        await trash.erase(removal)
        map.forget()
    }

    // MARK: - Restore

    func restore(_ removal: Removal) async {
        await trash.restore(removal)
        largeFiles.reload()
        duplicates.reload()
        map.forget()
        forgetScan()
        forgetApps()
    }

    private func forgetApps() {
        apps = []
        appPhase = .start
        appRound += 1
    }

    /// What was found no longer fits.
    private func forgetScan() {
        guard !isBusy else { return }
        groups = []
        chosen = []
        phase = .start
    }

    // MARK: - This Mac

    nonisolated static var library: URL { FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0] }

    static var running: Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    /// Only an app with Full Disk Access can open this file. Trying does not make macOS ask.
    static var hasFullDiskAccess: Bool {
        let descriptor = open(library.appendingPathComponent("Application Support/com.apple.TCC/TCC.db").path, O_RDONLY)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        return true
    }

    static func openLoginItems() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    static func openPrivacySettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
