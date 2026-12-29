import GuBoxKit
import SwiftUI

/// Installed features first; features that are not installed below
/// them, so they can still be found and installed. A right-click removes one.
struct SidebarView: View {
    @Environment(FeatureCatalog.self) private var catalog
    @Environment(NetworkRecorder.self) private var recorder
    @Binding var selection: AppSection?
    /// The feature whose removal waits for an answer.
    @State private var removing: AppSection?

    var body: some View {
        let installed = AppSection.features.filter { $0.isInstalled(in: catalog) }
        let missing = AppSection.features.filter { !$0.isInstalled(in: catalog) }

        List(selection: $selection) {
            Section(L10n.Sidebar.features) {
                ForEach(installed) { section in
                    row(for: section)
                        .contextMenu {
                            if section.isOptional {
                                Button(L10n.Install.remove(section.title)) { removing = section }
                            }
                        }
                }
            }
            if !missing.isEmpty {
                Section(L10n.Sidebar.notInstalled) {
                    ForEach(missing) { section in
                        row(for: section)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                row(for: .settings)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { UpdateCard() }
        .alert(
            L10n.Install.removeTitle(removing?.title ?? ""),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { section in
            Button(L10n.Install.removeConfirm, role: .destructive) { remove(section) }
            Button(L10n.Removal.cancel, role: .cancel) {}
        } message: { _ in
            Text(L10n.Install.removeDetail)
        }
    }

    private func remove(_ section: AppSection) {
        if section == .network { recorder.stop() }
        Task {
            if let feature = section.feature { await catalog.remove(feature) }
            if let page = section.page { await catalog.remove(page) }
        }
    }

    private func row(for section: AppSection) -> some View {
        NavigationLink(value: section) {
            Label(section.title, systemImage: section.symbol)
        }
    }
}
