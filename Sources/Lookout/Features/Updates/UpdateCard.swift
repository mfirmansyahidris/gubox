import LookoutKit
import SwiftUI

/// At the bottom of the sidebar while there is something to say about an update.
/// No `fixedSize` on its texts: that raises the window's minimum height far past its size.
struct UpdateCard: View {
    @Environment(UpdateCenter.self) private var updates
    @State private var showsNotes = false

    var body: some View {
        switch updates.phase {
        case .none:
            EmptyView()
        case .available(let update):
            card(L10n.Updates.available(update.manifest.version), symbol: "arrow.up.circle", tint: .accentColor) {
                if showsNotes {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(update.manifest.notes, id: \.self) { note in
                            Text("• \(note)")
                        }
                    }
                    .detailText()
                }
                HStack {
                    Button(L10n.Updates.update) { Task { await updates.install() } }
                        .buttonStyle(.borderedProminent)
                    if !update.manifest.notes.isEmpty {
                        Button(L10n.Updates.whatsNew) { showsNotes.toggle() }
                            .buttonStyle(.borderless)
                    }
                }
                .controlSize(.small)
            }
        case .downloading(let fraction):
            card(L10n.Updates.downloading, symbol: "arrow.down.circle", tint: .accentColor) {
                ProgressView(value: fraction)
                    .controlSize(.small)
            }
        case .restarting:
            card(L10n.Updates.restarting, symbol: "arrow.clockwise.circle", tint: .accentColor) {
                ProgressView(value: 1)
                    .controlSize(.small)
            }
        case .updated:
            card(L10n.Updates.updated(updates.version), symbol: "checkmark.circle", tint: .green) {}
        case .failed(let message):
            card(L10n.Updates.failed, symbol: "exclamationmark.triangle", tint: .orange) {
                Text(message)
                    .detailText()
                Button(L10n.Updates.tryAgain) { Task { await updates.retry() } }
                    .controlSize(.small)
            }
        }
    }

    private func card(
        _ title: String, symbol: String, tint: Color, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(title)
                    .fontWeight(.medium)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
            }
            content()
        }
        .font(.callout)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Layout.cardCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Layout.cardCornerRadius)
                .strokeBorder(Palette.cardBorder, lineWidth: 0.5)
        }
        .padding(10)
    }
}

private extension View {
    func detailText() -> some View {
        font(.caption)
            .foregroundStyle(.secondary)
    }
}
