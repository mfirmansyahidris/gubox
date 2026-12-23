import AppKit
import GuBoxKit
import GuBoxUpdate
import Observation

/// Looks for a new release when the dashboard opens and installs it on request. Nothing
/// runs while the dashboard is closed.
@MainActor
@Observable
final class UpdateCenter {
    enum Phase {
        case none
        case available(AvailableUpdate)
        case downloading(Double)
        case restarting
        /// This launch is the one right after an update.
        case updated
        case failed(message: String)
    }

    enum CheckResult {
        case checking, upToDate, failed
    }

    private(set) var phase: Phase = .none
    /// The outcome of the last check, for Settings and About.
    private(set) var checkResult: CheckResult?
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    @ObservationIgnored private let source = UpdateSource(info: Bundle.main.infoDictionary)
    @ObservationIgnored private let features: FeatureCatalog
    private static let updatedArgument = "--updated"

    init(features: FeatureCatalog) {
        self.features = features
    }

    /// False in builds made without a release key.
    var isEnabled: Bool { source != nil }

    var availableVersion: String? {
        if case .available(let update) = phase { update.manifest.version } else { nil }
    }

    /// The outcome of the last check, in words.
    var statusText: String? {
        switch checkResult {
        case .checking: L10n.Updates.checking
        case .upToDate: L10n.Updates.upToDate
        case .failed: L10n.Updates.checkFailed
        case nil: availableVersion.map(L10n.Updates.availableShort)
        }
    }

    private var isInstalling: Bool {
        switch phase {
        case .downloading, .restarting: true
        default: false
        }
    }

    /// Closing the window must not quit the dashboard while the apps are being swapped.
    var isRestarting: Bool {
        if case .restarting = phase { true } else { false }
    }

    func start() {
        if CommandLine.arguments.contains(Self.updatedArgument) {
            phase = .updated
        } else {
            Task { await check() }
        }
    }

    func check() async {
        guard let source, !isInstalling, checkResult != .checking else { return }
        checkResult = .checking
        do {
            if let update = try await source.check(dashboard: Bundle.main.bundleURL) {
                checkResult = nil
                // Update may have been clicked while this check ran.
                if !isInstalling {
                    phase = .available(update)
                }
            } else {
                checkResult = .upToDate
            }
        } catch {
            checkResult = .failed
        }
    }

    /// After a failure: the release may have been replaced meanwhile, so check again first.
    func retry() async {
        await check()
        if case .available = phase {
            await install()
        } else if checkResult == .failed {
            phase = .failed(message: L10n.Updates.errorDownload)
        } else if checkResult == .upToDate {
            phase = .none
        }
    }

    func install() async {
        guard case .available(let update) = phase else { return }
        phase = .downloading(0)
        var prepared: PreparedUpdate?
        do {
            let ready = try await update.prepare { [weak self] fraction in
                Task { @MainActor in self?.showProgress(fraction) }
            }
            prepared = ready
            phase = .restarting
            try await ready.install()
            try await openNewVersion()
            ready.cleanUp()
            NSApp.terminate(nil)
        } catch {
            prepared?.cleanUp()
            await features.startHelpers()
            phase = .failed(message: Self.message(for: error))
        }
    }

    private func showProgress(_ fraction: Double) {
        guard case .downloading(let shown) = phase, fraction > shown else { return }
        phase = .downloading(fraction)
    }

    /// The new dashboard starts the new helpers itself.
    private func openNewVersion() async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [Self.updatedArgument]
        _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }

    private static func message(for error: Error) -> String {
        switch error {
        case UpdateError.notAuthentic: L10n.Updates.errorNotAuthentic
        case UpdateError.unavailable, is URLError: L10n.Updates.errorDownload
        case UpdateError.notWritable: L10n.Updates.errorNotWritable
        case UpdateError.stillRunning(let app): L10n.Updates.errorStillRunning(app)
        default: L10n.Updates.errorInstall
        }
    }
}
