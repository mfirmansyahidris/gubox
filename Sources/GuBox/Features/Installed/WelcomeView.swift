import GuBoxKit
import SwiftUI

/// In place of Overview the first time guBOX opens without any feature: choose which to add.
struct WelcomeView: View {
    @Environment(FeatureCatalog.self) private var catalog
    /// Scroll needs Accessibility access, so it is left for the user to choose.
    @State private var chosen: Set<GuBoxFeature> = [.menuBar, .island]

    private var sections: [AppSection] {
        AppSection.features.filter { !$0.isInstalled(in: catalog) }
    }

    var body: some View {
        let features = sections.compactMap(\.feature).filter(chosen.contains)

        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Welcome.title)
                .font(.title2)
                .fontWeight(.semibold)
            Text(L10n.Welcome.body)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
                .padding(.bottom, 8)
            ForEach(sections) { section in
                if let feature = section.feature {
                    row(section, feature)
                    Divider()
                }
            }
            HStack {
                Button(title(count: features.count)) {
                    Task { await catalog.add(features) }
                }
                .buttonStyle(.borderedProminent)
                Button(L10n.Welcome.notNow) { catalog.closeWelcome() }
            }
            .controlSize(.large)
            .disabled(catalog.adding != nil)
            .padding(.top, 16)
        }
        .frame(maxWidth: 440)
        .padding(Layout.pagePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(L10n.Section.home)
    }

    private func title(count: Int) -> String {
        if catalog.adding != nil { return L10n.Install.adding }
        return count == 0 ? L10n.Welcome.next : L10n.Welcome.add(count)
    }

    private func row(_ section: AppSection, _ feature: GuBoxFeature) -> some View {
        Toggle(isOn: Binding(
            get: { chosen.contains(feature) },
            set: { if $0 { chosen.insert(feature) } else { chosen.remove(feature) } }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(section.title)
                Text(catalog.addErrors[feature] ?? L10n.Welcome.detail(feature))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 6)
        }
        .toggleStyle(.checkbox)
        .disabled(catalog.adding != nil)
        .padding(.vertical, 10)
    }
}
