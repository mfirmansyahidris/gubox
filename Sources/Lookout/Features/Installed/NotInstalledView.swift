import AppKit
import LookoutKit
import SwiftUI

/// Shown for a feature whose app is not installed: what it does and the Homebrew
/// command that installs it.
struct NotInstalledView: View {
    @Environment(FeatureCatalog.self) private var catalog
    let section: AppSection
    let feature: LookoutFeature
    @State private var copied = false

    var body: some View {
        ContentUnavailableView {
            Label(L10n.Install.title(section.title), systemImage: section.symbol)
        } description: {
            VStack(spacing: 6) {
                Text(section.summary)
                Text(L10n.Install.body)
            }
        } actions: {
            VStack(spacing: 10) {
                Text(feature.installCommand)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                HStack {
                    Button(copied ? L10n.Install.copied : L10n.Install.copy, action: copy)
                    Button(L10n.Install.checkAgain) { catalog.refresh() }
                }
            }
        }
        .navigationTitle(section.title)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(feature.installCommand, forType: .string)
        copied = true
    }
}
