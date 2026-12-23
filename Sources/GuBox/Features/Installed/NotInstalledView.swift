import GuBoxKit
import SwiftUI

/// Shown for a feature that is not installed: what it does and a button that adds it.
struct NotInstalledView: View {
    @Environment(FeatureCatalog.self) private var catalog
    let section: AppSection
    let feature: GuBoxFeature

    var body: some View {
        ContentUnavailableView {
            Label(L10n.Install.title(section.title), systemImage: section.symbol)
        } description: {
            Text(section.summary)
        } actions: {
            if catalog.canAdd(feature) {
                Button(L10n.Install.add(section.title)) { catalog.add([feature]) }
                    .buttonStyle(.borderedProminent)
            }
            if let error = catalog.addErrors[feature] {
                Text(error)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(section.title)
    }
}
