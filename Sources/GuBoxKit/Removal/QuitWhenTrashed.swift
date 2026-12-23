import AppKit

/// guBOX in the Trash takes its features along: this feature leaves Start at login and quits.
/// The Notch asks a question first instead (`RemovalNotice`).
@MainActor
public final class QuitWhenTrashed {
    private let watcher = AppTrashWatcher(app: GuBoxProcess.dashboardPlace)

    public init(_ feature: GuBoxFeature) {
        watcher.onTrashed = {
            FeatureLoginItem.leave(for: feature)
            NSApp.terminate(nil)
        }
        watcher.start()
    }
}
