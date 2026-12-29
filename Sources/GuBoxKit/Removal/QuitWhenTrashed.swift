import AppKit

/// guBOX in the Trash takes its features along: this feature leaves Start at login and quits.
/// The Notch asks a question first instead (`RemovalNotice`).
@MainActor
public final class QuitWhenTrashed {
    private let watcher = AppTrashWatcher(app: GuBoxProcess.dashboardPlace)

    public init(_ feature: GuBoxFeature) {
        watcher.onTrashed = {
            FeatureLoginItem.leave(for: feature)
            // The Notch asks what to do and takes guBOX Mic away itself, when it is there.
            if feature == .voice, VoiceDriver.isInstalled, !GuBoxProcess.isRunning(GuBoxProcess.islandID) {
                _ = VoiceDriver.remove.runHere()
            }
            NSApp.terminate(nil)
        }
        watcher.start()
    }
}
