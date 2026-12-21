import LookoutKit
import Observation

/// A feature's "start at login" switch, as the dashboard shows it. The feature's own
/// helper registers itself with macOS (`FeatureLoginItem`); this only asks and listens.
@MainActor
@Observable
final class LoginItem {
    let feature: LookoutFeature
    private(set) var isEnabled = false
    private(set) var needsApproval = false

    init(feature: LookoutFeature) {
        self.feature = feature
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        needsApproval = false
        FeatureLoginItem.setWanted(enabled, for: feature)
        // A helper that is not running applies it when it starts.
        if !LookoutProcess.isRunning(feature.bundleID), let url = feature.appURL {
            LookoutProcess.launch(url)
        }
    }

    func refresh() {
        let status = FeatureLoginItem.status(of: feature)
        isEnabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }
}
