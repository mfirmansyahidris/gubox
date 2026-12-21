import LookoutKit
import SwiftUI

/// Installed features first; features that are not installed (or not built yet)
/// below them, so they can still be found and installed.
struct SidebarView: View {
    @Environment(FeatureCatalog.self) private var catalog
    @Binding var selection: AppSection?

    var body: some View {
        let installed = AppSection.features.filter { $0.isInstalled(in: catalog) }
        let missing = AppSection.features.filter { !$0.isInstalled(in: catalog) }

        List(selection: $selection) {
            Section(L10n.Sidebar.features) {
                ForEach(installed) { section in
                    row(for: section)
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
    }

    private func row(for section: AppSection) -> some View {
        NavigationLink(value: section) {
            HStack {
                Label(section.title, systemImage: section.symbol)
                Spacer()
                if !section.isAvailable {
                    SoonBadge()
                }
            }
        }
    }
}

struct SoonBadge: View {
    var text = L10n.Sidebar.soon

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
    }
}
