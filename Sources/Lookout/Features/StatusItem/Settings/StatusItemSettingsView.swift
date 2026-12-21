import LookoutKit
import SwiftUI

/// Menu bar item settings in three columns under a live preview: the user's items
/// (drag to reorder, add from the catalog), the selected item's options, and a panel
/// on the right for settings of the whole page.
struct StatusItemSettingsView<Panel: View>: View {
    @Environment(AppSettings.self) private var settings
    @State private var selection: StatusMetric?
    @ViewBuilder let panel: () -> Panel

    var body: some View {
        VStack(spacing: 0) {
            StatusItemPreview()
                .padding(16)
            Divider()
            HStack(spacing: 0) {
                itemList
                    .frame(width: 230)
                Divider()
                if let selected = selectedMetric {
                    StatusItemDetailForm(metric: selected)
                        .id(selected)
                } else {
                    Text(L10n.StatusItem.noItems)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                panel()
                    .frame(width: 250)
            }
            // The columns scroll; let them give up height to the preview above.
            .frame(minHeight: 0, maxHeight: .infinity)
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

            Text(settings.statusItemLayout == .grouped ? L10n.StatusItem.footerGrouped : L10n.StatusItem.footer)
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

/// Together or separately, and the gap between grouped metrics, laid out for the
/// narrow settings panel.
struct StatusItemLayoutControls: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.StatusItem.layout)
                Picker(L10n.StatusItem.layout, selection: $settings.statusItemLayout) {
                    ForEach(StatusItemLayout.allCases) { layout in
                        Text(layout.title).tag(layout)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.StatusItem.gap)
                    Spacer()
                    Text(L10n.StatusItem.points(settings.statusItemGap))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { Double(settings.statusItemGap) },
                    set: { settings.statusItemGap = Int($0.rounded()) }
                ), in: Double(StatusItemLayout.gapRange.lowerBound)...Double(StatusItemLayout.gapRange.upperBound), step: 1)
                .labelsHidden()
            }
            // Separate items are spaced by macOS itself.
            .disabled(settings.statusItemLayout != .grouped)

            PanelCaption(settings.statusItemLayout == .grouped ? L10n.StatusItem.layoutFooterGrouped : L10n.StatusItem.layoutFooterSeparate)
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
            HStack(spacing: Self.separateSpacing) {
                Spacer()
                if settings.statusItemLayout == .grouped {
                    Image(nsImage: StatusItemRenderer.groupImage(
                        for: settings.visibleStatusItems.map { ($0, values(for: $0)) },
                        gap: CGFloat(settings.statusItemGap)
                    ).image)
                } else {
                    ForEach(settings.visibleStatusItems) { entry in
                        Image(nsImage: StatusItemRenderer.image(for: entry, values: values(for: entry)))
                    }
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

    /// About the space macOS leaves between separate menu bar items.
    private static let separateSpacing: CGFloat = 8

    private func values(for entry: StatusItemEntry) -> StatusValues {
        StatusValues(metric: entry.metric, monitor: monitor, graph: true)
    }

    /// The dashboard reads temperatures only while their preview is on screen.
    private func updateSensors() {
        monitor.temperatureSensors = Set(settings.visibleStatusItems.compactMap(\.metric.temperatureSensor))
    }
}
