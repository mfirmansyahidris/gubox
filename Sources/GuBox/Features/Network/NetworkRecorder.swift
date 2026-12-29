import AppKit
import GuBoxKit
import GuBoxNetwork
import Observation

/// What the Network page records, and the lines it shows. It outlives the page, so a recording
/// goes on while another page is open. Nothing runs until Record is pressed.
@MainActor @Observable
final class NetworkRecorder {
    enum Target: Hashable {
        case claudeCode
        case app(URL)

        var name: String {
            switch self {
            case .claudeCode: L10n.NetworkAnalyzer.claudeCode
            case .app(let url): url.deletingPathExtension().lastPathComponent
            }
        }
    }

    enum Mode: CaseIterable {
        /// One app, opened by guBOX; no network setting changes.
        case apps
        /// The whole Mac, through firewall rules that exist only while recording.
        case log

        var title: String { self == .apps ? L10n.NetworkAnalyzer.apps : L10n.NetworkAnalyzer.log }
    }

    var mode = Mode.apps {
        didSet {
            guard mode != oldValue else { return }
            message = nil
            isAsking = false
            filter = EntryFilter()
            clear()
            processes = []
        }
    }
    /// Log changes the firewall, so Record asks first.
    private(set) var isAsking = false
    /// The programs seen in this recording, for the App filter of Log.
    private(set) var processes: Set<String> = []

    var target = Target.claudeCode { didSet { if target != oldValue { message = nil } } }
    /// The folder Claude Code opens in.
    private(set) var folder: URL
    private(set) var isRecording = false
    private(set) var isStarting = false
    /// Replaces the usual explanation above the filters, for problems and after stopping.
    private(set) var message: String?

    var filter = EntryFilter() { didSet { if filter != oldValue { refilter() } } }
    private(set) var log = RequestLog()
    /// Ids of the lines that match the filter, oldest first.
    private(set) var visible: [Int] = []
    var selection: Int?

    /// Ids of the lines whose server was reported, oldest first.
    private(set) var suspicious: [Int] = []
    /// Nil until the first download.
    private(set) var threats: ThreatList?
    @ObservationIgnored private var isDownloading = false
    @ObservationIgnored private var lastDownload: Date?
    /// What the Notch was told about in this recording.
    @ObservationIgnored private var alerted: Set<String> = []
    private static let threatFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "guBOX/Reported servers")

    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var macRecording: MacRecording?
    @ObservationIgnored private var timer: Timer?
    /// Keeps macOS from slowing the proxy down while another app is in front.
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var knowsProcess = false
    @ObservationIgnored private var stoppedAt: Date?
    /// Answers an agent that asks for the connections, while recording.
    @ObservationIgnored private var agents: AgentListener?

    private static let folderKey = "network.folder"

    init() {
        Recording.removeLeftovers()
        threats = ThreatList(in: Self.threatFolder)
        folder = GuBoxProcess.sharedDefaults.string(forKey: Self.folderKey).map { URL(filePath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser
    }

    func chooseFolder(_ url: URL) {
        folder = url
        message = nil
        GuBoxProcess.sharedDefaults.set(url.path, forKey: Self.folderKey)
    }

    // MARK: - Reported servers

    /// Downloads the list if it is a day old. Asked while the page is open and while recording,
    /// so nothing is downloaded when Network is not used.
    func updateThreats() {
        guard !isDownloading, ThreatList.isDue(updated: threats?.updated, lastTry: lastDownload) else { return }
        isDownloading = true
        lastDownload = Date()
        Task {
            defer { isDownloading = false }
            // One that fails keeps the old list.
            guard let new = try? await ThreatList.download(to: Self.threatFolder) else { return }
            threats = new
            checkAgain()
        }
    }

    /// The lines already there, after the list changed.
    private func checkAgain() {
        suspicious = []
        for entry in log.entries { log.apply(checked(entry)) }
        refilter()
    }

    private func checked(_ entry: Entry) -> Entry {
        guard let threats, threats.reports(host: entry.host, address: entry.address) else { return entry.isSuspicious ? cleared(entry) : entry }
        var entry = entry
        entry.isSuspicious = true
        // Nearly always at the end, so looked for from there.
        let before = suspicious.lastIndex { $0 <= entry.id }
        if before.map({ suspicious[$0] != entry.id }) ?? true {
            suspicious.insert(entry.id, at: before.map { $0 + 1 } ?? 0)
            let host = entry.host.isEmpty ? entry.address : entry.host
            if isRecording, alerted.insert(entry.process + "\n" + host).inserted {
                GuBoxMessage.suspiciousConnection.post(section: entry.process + "\n" + host, to: GuBoxProcess.islandID)
            }
        }
        return entry
    }

    private func cleared(_ entry: Entry) -> Entry {
        var entry = entry
        entry.isSuspicious = false
        return entry
    }

    /// From the Notch's alert.
    func showSuspicious() {
        var filter = EntryFilter()
        filter.suspiciousOnly = true
        self.filter = filter
    }

    // MARK: - Recording

    /// The Record button.
    func record() {
        if mode == .log, !isAsking { isAsking = true } else { start() }
    }

    func cancelAsking() { isAsking = false }

    func start() {
        guard !isRecording, !isStarting else { return }
        isAsking = false
        if mode == .apps, case .app(let url) = target, let id = Bundle(url: url)?.bundleIdentifier,
           !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            message = L10n.NetworkAnalyzer.alreadyOpen(target.name)
            return
        }
        isStarting = true
        message = nil
        Task {
            defer { isStarting = false }
            switch mode {
            case .apps: await startApp()
            case .log: await startMac()
            }
        }
    }

    private func startApp() async {
        var started: Recording?
        do {
            let recording = try Recording()
            started = recording
            try await recording.start()
            try await launch(with: recording)
            self.recording = recording
            began()
        } catch {
            started?.stop()
            message = L10n.NetworkAnalyzer.notOpened(target.name)
        }
    }

    private func startMac() async {
        let recording = MacRecording()
        // Kept from the start, so that quitting during the password dialog cleans up too.
        macRecording = recording
        recording.redirect.onLost = { [weak self] in
            DispatchQueue.main.async { self?.stop(because: L10n.NetworkAnalyzer.lost) }
        }
        do {
            try await recording.start()
            began()
        } catch {
            macRecording = nil
            message = (error as? Redirect.Failure).map(\.isCancelled) == true ? L10n.NetworkAnalyzer.noPassword : L10n.NetworkAnalyzer.noRules
        }
    }

    private func began() {
        clear()
        processes = []
        alerted = []
        stoppedAt = nil
        isRecording = true
        agents = AgentListener(at: AgentSocket.dashboard) { [weak self] call in
            guard let self, case .connections(let app) = call.request, AgentTool.connections.isOffered(hasNotch: false) else {
                return call.answer(.failed("The user switched this off in guBOX."))
            }
            call.answer(.done(self.log.connections(app: app)))
        }
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Recording requests")
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop(because reason: String? = nil) {
        guard isRecording else {
            macRecording?.stop()   // still waiting for the password
            return
        }
        timer?.invalidate()
        timer = nil
        recording?.stop()
        macRecording?.stop()
        collect()
        recording = nil
        macRecording = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        stoppedAt = Date()
        isRecording = false
        agents?.stop()
        agents = nil
        message = reason ?? (mode == .log
            ? L10n.NetworkAnalyzer.stoppedLog
            : L10n.NetworkAnalyzer.stoppedApps(target.name))
    }

    private func launch(with recording: Recording) async throws {
        knowsProcess = false
        switch target {
        case .claudeCode:
            let script = try recording.terminalScript(command: "claude", directory: folder)
            guard NSWorkspace.shared.open(script) else { throw CocoaError(.fileReadUnknown) }
        case .app(let url):
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.environment = recording.environment
            let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            recording.proxy.setRoot(app.processIdentifier)
            knowsProcess = true
        }
    }

    private func tick() {
        ticks += 1
        // Once a minute.
        if ticks % 600 == 1 { updateThreats() }
        if mode == .apps, !knowsProcess, let pid = recording?.terminalProcess {
            recording?.proxy.setRoot(pid)
            knowsProcess = true
        }
        collect()
        // Lines leave a "last seconds" view as time passes, also when nothing new comes in.
        if filter.seconds != nil, ticks % 10 == 0 { refilter() }
    }

    // MARK: - Lines

    private var now: Date { stoppedAt ?? Date() }

    private func collect() {
        guard let changes = recording?.proxy.takeChanges() ?? macRecording?.relay.takeChanges(), !changes.isEmpty else { return }
        let now = now
        for change in changes {
            let entry = checked(change)
            log.apply(entry)
            if mode == .log, !processes.contains(entry.process) { processes.insert(entry.process) }
            guard entry.id >= log.firstID else { continue }
            let place = place(of: entry.id)
            let isShown = place < visible.count && visible[place] == entry.id
            if filter.matches(entry, now: now) {
                if !isShown { visible.insert(entry.id, at: place) }
            } else if isShown {
                visible.remove(at: place)
            }
        }
        if let first = suspicious.first, first < log.firstID { suspicious.removeAll { $0 < log.firstID } }
        if let first = visible.first, first < log.firstID { visible.removeFirst(place(of: log.firstID)) }
    }

    /// Where an id is, or belongs, in `visible`.
    private func place(of id: Int) -> Int {
        if visible.last.map({ $0 < id }) ?? true { return visible.count }
        var low = 0, high = visible.count
        while low < high {
            let middle = (low + high) / 2
            if visible[middle] < id { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private func refilter() {
        let now = now
        visible = log.entries.filter { filter.matches($0, now: now) }.map(\.id)
    }

    func clear() {
        log.clear()
        visible = []
        suspicious = []
        selection = nil
    }
}
