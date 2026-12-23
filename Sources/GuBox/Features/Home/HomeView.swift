import GuBoxKit
import SwiftUI

/// The first page: this Mac and how it is doing. The order fills four columns: the Mac and
/// its live metrics, the disk and the top apps, how the disk wears, then battery and heat.
struct HomeView: View {
    private enum Card {
        case mac, cpu, memory, network
        case disk, topCPU, topMemory, topNetwork
        case topDisk, health, writes
        case battery, topBattery, temperature
    }

    private struct Cell: Hashable {
        let card: Card
        var span = 1
    }

    @Environment(BatteryHistory.self) private var battery
    @State private var wear = DiskWear()
    @State private var top = TopApps()
    @State private var cooling = Cooling()
    @State private var columns = 4

    var body: some View {
        ScrollView {
            Grid(horizontalSpacing: Layout.gridSpacing, verticalSpacing: Layout.gridSpacing) {
                ForEach(rows, id: \.self) { row in
                    GridRow {
                        ForEach(row, id: \.self) { cell in
                            view(for: cell.card).gridCellColumns(cell.span)
                        }
                    }
                }
            }
            .onGeometryChange(for: Int.self) { Self.columns(in: $0.size.width) } action: { columns = $0 }
            .padding(Layout.pagePadding)
        }
        .navigationTitle(L10n.Section.home)
        .task { await wear.run() }
        .task { await battery.run() }
        .task { await top.run() }
        .task { await cooling.run() }
    }

    /// Fills every row, with or without a battery.
    private var cells: [Cell] {
        let first: [Card] = [.mac, .cpu, .memory, .network, .disk, .topCPU, .topMemory, .topNetwork, .topDisk, .health]
        let rest = battery.status == nil
            ? [Cell(card: .writes), Cell(card: .temperature)]
            : [Cell(card: .writes, span: 2), Cell(card: .battery, span: 2), Cell(card: .topBattery), Cell(card: .temperature)]
        return first.map { Cell(card: $0) } + rest
    }

    private var rows: [[Cell]] {
        var rows: [[Cell]] = []
        var free = 0
        for cell in cells {
            let cell = Cell(card: cell.card, span: min(cell.span, columns))
            if cell.span > free {
                rows.append([])
                free = columns
            }
            rows[rows.count - 1].append(cell)
            free -= cell.span
        }
        return rows
    }

    /// Four, or half as many while they would be too narrow. Never three: that would leave gaps.
    private nonisolated static func columns(in width: CGFloat) -> Int {
        [4, 2].first { (width + Layout.gridSpacing) / CGFloat($0) >= Layout.cardMinWidth + Layout.gridSpacing } ?? 1
    }

    @ViewBuilder
    private func view(for card: Card) -> some View {
        switch card {
        case .mac: SystemInfoCard()
        case .cpu: CPUCard()
        case .memory: MemoryCard()
        case .network: NetworkCard()
        case .disk: DiskCard()
        case .topCPU: TopAppsCard(kind: .cpu, top: top)
        case .topMemory: TopAppsCard(kind: .memory, top: top)
        case .topNetwork: TopAppsCard(kind: .network, top: top)
        case .topDisk: TopAppsCard(kind: .disk, top: top)
        case .health: SSDHealthCard(wear: wear)
        case .writes: DiskWritesCard(wear: wear)
        case .battery: BatteryCard(isWide: columns > 1)
        case .topBattery: TopAppsCard(kind: .battery, top: top)
        case .temperature: TemperatureCard(cooling: cooling)
        }
    }
}
