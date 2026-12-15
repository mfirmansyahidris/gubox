import LookoutKit
import SwiftUI

/// Menu bar item settings: a live preview, the user's items (drag to reorder, add
/// from the catalog), and the selected item's options.
struct StatusItemSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var selection: StatusMetric?

    var body: some View {
        VStack(spacing: 0) {
            StatusItemPreview()
                .padding(16)
            Divider()
            HStack(spacing: 0) {
                itemList
                    .frame(width: 240)
                Divider()
                if let selected = selectedMetric {
                    StatusItemDetailForm(metric: selected)
                        .id(selected)
                } else {
                    Text(L10n.StatusItem.noItems)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    /// The selection, or the first item when the selection was removed.
    private var selectedMetric: StatusMetric? {
        if let selection, settings.statusItems.contains(where: { $0.metric == selection }) {
            return selection
        }
        return settings.statusItems.first?.metric
    }

    private var itemList: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(selection: Binding(get: { selectedMetric }, set: { selection = $0 })) {
                ForEach(settings.statusItems) { entry in
                    StatusItemRow(entry: entry)
                        .tag(entry.metric)
                        .contextMenu {
                            Button(L10n.StatusItem.removeItem) { settings.removeStatusItem(entry.metric) }
                        }
                }
                .onMove { source, destination in
                    settings.moveStatusItems(fromOffsets: source, toOffset: destination)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            Menu {
                ForEach(settings.addableStatusMetrics) { metric in
                    Button {
                        settings.addStatusItem(metric)
                        selection = metric
                    } label: {
                        Label(metric.title, systemImage: metric.symbol)
                    }
                }
            } label: {
                Label(L10n.StatusItem.addItem, systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(settings.addableStatusMetrics.isEmpty)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)

            Text(L10n.StatusItem.footer)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
        }
    }
}

/// One item in the list: drag to reorder, switch it on or off in place.
private struct StatusItemRow: View {
    @Environment(AppSettings.self) private var settings
    let entry: StatusItemEntry

    var body: some View {
        HStack(spacing: 8) {
            Label(entry.metric.title, systemImage: entry.metric.symbol)
            Spacer()
            Toggle(L10n.StatusItem.show, isOn: Binding(
                get: { entry.config.isVisible },
                set: { value in settings.updateStatusConfig(for: entry.metric) { $0.isVisible = value } }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
    }
}

/// The menu bar items exactly as they are drawn, updating live.
private struct StatusItemPreview: View {
    @Environment(AppSettings.self) private var settings
    @Environment(SystemMonitor.self) private var monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.StatusItem.preview)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Spacer()
                ForEach(settings.visibleStatusItems) { entry in
                    Image(nsImage: StatusItemRenderer.image(
                        for: entry,
                        values: StatusValues(metric: entry.metric, monitor: monitor, graph: true)
                    ))
                }
            }
            .frame(height: 22)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.bar, in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.cardBorder, lineWidth: 0.5)
            }
        }
        .onAppear { updateSensors() }
        .onChange(of: settings.visibleStatusItems) { updateSensors() }
    }

    /// The dashboard reads temperatures only while their preview is on screen.
    private func updateSensors() {
        monitor.temperatureSensors = Set(settings.visibleStatusItems.compactMap(\.metric.temperatureSensor))
    }
}
