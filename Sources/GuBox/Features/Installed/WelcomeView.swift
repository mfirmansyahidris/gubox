import GuBoxKit
import SwiftUI

/// In place of Overview the first time guBOX opens without any feature: choose which to add.
struct WelcomeView: View {
    @Environment(FeatureCatalog.self) private var catalog
    /// The rest is left for the user to choose; some of it needs permissions.
    @State private var chosen: Set<AppSection> = [.menuBar, .island]

    private var sections: [AppSection] {
        AppSection.features.filter { !$0.isInstalled(in: catalog) }
    }

    var body: some View {
        let features = sections.filter(chosen.contains)

        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Welcome.title)
                .font(.title2)
                .fontWeight(.semibold)
            Text(L10n.Welcome.body)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
                .padding(.bottom, 8)
            ForEach(sections) { section in
                row(section)
                Divider()
            }
            HStack {
                Button(features.isEmpty ? L10n.Welcome.next : L10n.Welcome.add(features.count)) { catalog.add(features) }
                    .buttonStyle(.borderedProminent)
                Button(L10n.Welcome.notNow) { catalog.closeWelcome() }
            }
            .controlSize(.large)
            .padding(.top, 16)
        }
        .frame(maxWidth: 440)
        .padding(Layout.pagePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(L10n.Section.home)
    }

    private func row(_ section: AppSection) -> some View {
        Toggle(isOn: Binding(
            get: { chosen.contains(section) },
            set: { if $0 { chosen.insert(section) } else { chosen.remove(section) } }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(section.title)
                Text(catalog.addErrors[section] ?? L10n.Welcome.detail(section.rawValue))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 6)
        }
        .toggleStyle(.checkbox)
        .padding(.vertical, 10)
    }
}
