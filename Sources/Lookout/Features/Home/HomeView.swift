import LookoutKit
import SwiftUI

/// The first page: how this Mac is doing, one card per metric.
struct HomeView: View {
    @State private var wear = DiskWear()
    private let columns = [GridItem(.adaptive(minimum: Layout.cardMinWidth), spacing: Layout.gridSpacing, alignment: .top)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: Layout.gridSpacing) {
                CPUCard()
                MemoryCard()
                NetworkCard()
                DiskCard()
                SystemInfoCard()
                SSDHealthCard(wear: wear)
                DiskWritesCard(wear: wear)
                TopDiskAppsCard(wear: wear)
            }
            .padding(Layout.pagePadding)
        }
        .navigationTitle(L10n.Section.home)
        .task { await wear.run() }
    }
}
