import GuBoxKit
import SwiftUI

/// At the bottom of the sidebar while there is something to say about an update.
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
                    DetailText(lines: update.manifest.notes.map { "• \($0)" })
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
                DetailText(lines: [message])
                Button(L10n.Updates.tryAgain) { Task { await updates.retry() } }
                    .controlSize(.small)
            }
        }
    }

    private func card(
        _ title: String, symbol: String, tint: Color, @ViewBuilder content: () -> some View
    ) -> some View {
        FullHeight {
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

/// Small lines that scroll when they need more than `tallest`.
private struct DetailText: View {
    let lines: [String]

    private static let tallest: CGFloat = 120

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(lines, id: \.self) { Text($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: Self.tallest)
        .scrollBounceBehavior(.basedOnSize)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Gives one view the height it needs at its width, however little is offered: text cuts
/// itself off to fit instead of wrapping. `fixedSize` does that too, but for the window's
/// minimum size it also measures text at no width at all, which comes out far too tall.
private struct FullHeight: SwiftUI.Layout {
    private static let narrowest: CGFloat = 130

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { max($0, Self.narrowest) }
        return subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
