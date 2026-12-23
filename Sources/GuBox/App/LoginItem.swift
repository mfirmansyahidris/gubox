import GuBoxKit
import Observation

/// A feature's "start at login" switch, as the dashboard shows it. The feature's own
/// helper registers itself with macOS (`FeatureLoginItem`); this only asks and listens.
@MainActor
@Observable
final class LoginItem {
    let feature: GuBoxFeature
    private(set) var isEnabled = false
    private(set) var needsApproval = false

    init(feature: GuBoxFeature) {
        self.feature = feature
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        needsApproval = false
        FeatureLoginItem.setWanted(enabled, for: feature)
        // A helper that is not running applies it when it starts.
        if !GuBoxProcess.isRunning(feature.bundleID), let url = feature.appURL {
            GuBoxProcess.launch(url)
        }
    }

    func refresh() {
        let status = FeatureLoginItem.status(of: feature)
        isEnabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }
}
