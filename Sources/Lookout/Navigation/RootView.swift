import SwiftUI

/// Main window: sidebar on the left, the selected section on the right.
/// Owns the monitoring lifecycle so sampling stops when the window closes.
struct RootView: View {
    @Environment(SystemMonitor.self) private var monitor
    @Environment(AppSettings.self) private var settings
    @State private var selection: AppSection? = .home

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selection)
                .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } detail: {
            detail(for: selection ?? .home)
        }
        .onAppear {
            settings.applyAppearance()
            monitor.start()
        }
        .onDisappear { monitor.stop() }
        .onChange(of: settings.refreshInterval, initial: true) { _, interval in
            monitor.interval = interval.duration
        }
    }

    @ViewBuilder
    private func detail(for section: AppSection) -> some View {
        switch section {
        case .home:
            HomeView { selection = $0 }
        case .system:
            SystemView()
        case .settings:
            SettingsView()
        case .scroll, .menuBar, .island:
            ComingSoonView(section: section)
        }
    }
}
