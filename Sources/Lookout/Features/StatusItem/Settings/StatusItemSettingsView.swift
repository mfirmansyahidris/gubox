import LookoutKit
import SwiftUI

/// Menu bar item settings: a live preview, the list of metrics, and the selected metric's options.
struct StatusItemSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var selection: StatusMetric = .cpu

    var body: some View {
        VStack(spacing: 0) {
            StatusItemPreview()
                .padding(16)
            Divider()
            HStack(spacing: 0) {
                itemList
                    .frame(width: 190)
                Divider()
                StatusItemDetailForm(metric: selection)
                    .id(selection)
            }
        }
    }

    private var itemList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(StatusMetric.allCases) { metric in
                StatusItemRow(metric: metric, isSelected: metric == selection) {
                    selection = metric
                }
            }
            Spacer()
            Text(L10n.StatusItem.footer)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
        }
        .padding(8)
    }
}

/// One metric in the list: select it to edit, switch it on or off in place.
private struct StatusItemRow: View {
    @Environment(AppSettings.self) private var settings
    let metric: StatusMetric
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Label(metric.title, systemImage: metric.symbol)
            Spacer()
            Toggle(L10n.StatusItem.show, isOn: Binding(
                get: { settings.statusConfig(for: metric).isVisible },
                set: { value in settings.updateStatusConfig(for: metric) { $0.isVisible = value } }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(isSelected ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.2) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
    }
}

/// The menu bar item exactly as it is drawn, updating live.
private struct StatusItemPreview: View {
    @Environment(AppSettings.self) private var settings
    @Environment(SystemMonitor.self) private var monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.StatusItem.preview)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Image(nsImage: previewImage)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
            }
            .padding(.vertical, 4)
            .background(.bar, in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.cardBorder, lineWidth: 0.5)
            }
        }
    }

    private var previewImage: NSImage {
        let items = settings.visibleStatusItems
        let snapshot = StatusSnapshot(monitor: monitor, graphs: true)
        return StatusItemRenderer.render(items: items, snapshot: snapshot)
    }
}
