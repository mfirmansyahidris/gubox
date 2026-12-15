import SwiftUI

/// The dashboard window and menu bar item are managed in AppKit (see `AppEnvironment`)
/// so they can be created and released on demand. SwiftUI provides the main menu
/// and the standard Settings window (⌘,).
@main
struct LookoutApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .environment(appDelegate.environment.settings)
                .frame(width: 520)
        }
    }
}
