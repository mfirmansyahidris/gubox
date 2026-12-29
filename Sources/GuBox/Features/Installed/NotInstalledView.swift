import GuBoxKit
import SwiftUI

/// Shown for a feature that is not installed: what it does and a button that adds it.
struct NotInstalledView: View {
    @Environment(FeatureCatalog.self) private var catalog
    let section: AppSection

    var body: some View {
        ContentUnavailableView {
            Label(L10n.Install.title(section.title), systemImage: section.symbol)
        } description: {
            Text(section.summary)
        } actions: {
            if catalog.canAdd(section) {
                Button(L10n.Install.add(section.title)) { catalog.add([section]) }
                    .buttonStyle(.borderedProminent)
            }
            if let error = catalog.addErrors[section] {
                Text(error)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(section.title)
    }
}
