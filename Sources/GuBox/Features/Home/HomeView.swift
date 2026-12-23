import GuBoxKit
import SwiftUI

/// The first page: this Mac and how it is doing. The order fills four columns with two rows:
/// the Mac and its live metrics, then everything about the disk.
struct HomeView: View {
    private enum Card: CaseIterable {
        case mac, cpu, memory, network
        case disk, health, writes, apps
    }

    @State private var wear = DiskWear()
    @State private var columns = 4

    var body: some View {
        ScrollView {
            Grid(horizontalSpacing: Layout.gridSpacing, verticalSpacing: Layout.gridSpacing) {
                ForEach(rows, id: \.self) { row in
                    GridRow {
                        ForEach(row, id: \.self, content: view)
                    }
                }
            }
            .onGeometryChange(for: Int.self) { Self.columns(in: $0.size.width) } action: { columns = $0 }
            .padding(Layout.pagePadding)
        }
        .navigationTitle(L10n.Section.home)
        .task { await wear.run() }
    }

    private var rows: [[Card]] {
        let cards = Card.allCases
        return stride(from: 0, to: cards.count, by: columns).map { Array(cards[$0..<min($0 + columns, cards.count)]) }
    }

    /// Four, or half as many while they would be too narrow. Never three: that would split
    /// the disk cards over the rows.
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
        case .health: SSDHealthCard(wear: wear)
        case .writes: DiskWritesCard(wear: wear)
        case .apps: TopDiskAppsCard(wear: wear)
        }
    }
}
