import GuBoxKit
import SwiftUI

/// Main window: sidebar on the left, the selected section on the right.
struct RootView: View {
    @Environment(Navigator.self) private var navigator
    @Environment(FeatureCatalog.self) private var catalog

    var body: some View {
        @Bindable var navigator = navigator

        NavigationSplitView {
            SidebarView(selection: $navigator.selection)
                .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } detail: {
            detail(for: navigator.selection ?? .home)
        }
    }

    @ViewBuilder
    private func detail(for section: AppSection) -> some View {
        if !section.isInstalled(in: catalog) {
            NotInstalledView(section: section)
        } else {
            page(for: section)
        }
    }

    @ViewBuilder
    private func page(for section: AppSection) -> some View {
        switch section {
        case .home:
            if catalog.showsWelcome {
                WelcomeView()
            } else {
                HomeView()
            }
        case .settings:
            SettingsView()
        case .menuBar:
            MenuBarView()
        case .scroll:
            ScrollFeatureView()
        case .island:
            IslandFeatureView()
        case .voice:
            VoiceFeatureView()
        case .android:
            AndroidView()
        case .network:
            NetworkView()
        case .cleaner:
            CleanerView()
        case .agent:
            AgentView()
        }
    }
}
