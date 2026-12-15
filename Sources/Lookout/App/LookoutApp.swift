import SwiftUI

@main
struct LookoutApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var settings = AppSettings()
    @State private var monitor = SystemMonitor()

    var body: some Scene {
        Window(L10n.App.name, id: "main") {
            RootView()
                .environment(settings)
                .environment(monitor)
                .frame(minWidth: 760, minHeight: 520)
        }
        .defaultSize(width: 1000, height: 680)
        .windowToolbarStyle(.unified)
    }
}
