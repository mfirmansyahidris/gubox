import LookoutCore
import LookoutKit
import SwiftUI

/// Dashboard: a compact live overview plus a tile for every feature.
struct HomeView: View {
    @Environment(SystemMonitor.self) private var monitor
    let open: (AppSection) -> Void

    private let columns = [GridItem(.adaptive(minimum: Layout.tileMinWidth), spacing: Layout.gridSpacing)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                header
                LazyVGrid(columns: columns, spacing: Layout.gridSpacing) {
                    cpuTile
                    memoryTile
                    networkTile
                    diskTile
                }
                Text(L10n.Home.features)
                    .font(.title3.weight(.semibold))
                LazyVGrid(columns: columns, spacing: Layout.gridSpacing) {
                    ForEach(AppSection.homeFeatures) { section in
                        FeatureTile(section: section) { open(section) }
                    }
                }
            }
            .padding(Layout.pagePadding)
        }
        .navigationTitle(L10n.Section.home)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.Home.title)
                .font(.largeTitle.weight(.semibold))
            Text(L10n.Home.subtitle(chip: monitor.info.chip, osVersion: monitor.info.osVersion))
                .foregroundStyle(.secondary)
        }
    }

    private var cpuTile: some View {
        OverviewTile(
            title: L10n.Metric.cpu, symbol: "cpu", tint: Palette.cpu,
            value: Formatters.percent(monitor.cpu.total),
            caption: L10n.CPU.cores(monitor.info.logicalCores),
            series: [SparklineSeries(id: "cpu", values: monitor.cpuHistory.values, tint: Palette.cpu)],
            maximum: 1
        ) { open(.system) }
    }

    private var memoryTile: some View {
        OverviewTile(
            title: L10n.Metric.memory, symbol: "memorychip", tint: Palette.memory,
            value: monitor.memory.map { Formatters.memory($0.used) } ?? "–",
            caption: monitor.memory.map { Formatters.percent($0.usedFraction) } ?? "",
            series: [SparklineSeries(id: "memory", values: monitor.memoryHistory.values, tint: Palette.memory)],
            maximum: 1
        ) { open(.system) }
    }

    private var networkTile: some View {
        OverviewTile(
            title: L10n.Metric.network, symbol: "network", tint: Palette.download,
            value: "↓ " + Formatters.rate(monitor.network.downloadPerSecond),
            caption: "↑ " + Formatters.rate(monitor.network.uploadPerSecond),
            series: [
                SparklineSeries(id: "down", values: monitor.downloadHistory.values, tint: Palette.download),
                SparklineSeries(id: "up", values: monitor.uploadHistory.values, tint: Palette.upload)
            ],
            maximum: nil
        ) { open(.system) }
    }

    private var diskTile: some View {
        OverviewTile(
            title: L10n.Metric.disk, symbol: "internaldrive", tint: Palette.disk,
            value: monitor.disk.map { L10n.Disk.free(Formatters.storage($0.availableCapacity)) } ?? "–",
            caption: monitor.disk.map { Formatters.percent($0.usedFraction) } ?? "",
            series: [
                SparklineSeries(id: "read", values: monitor.diskReadHistory.values, tint: Palette.disk),
                SparklineSeries(id: "write", values: monitor.diskWriteHistory.values, tint: Palette.diskWrite)
            ],
            maximum: nil
        ) { open(.system) }
    }
}
