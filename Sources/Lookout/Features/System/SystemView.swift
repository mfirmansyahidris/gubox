import LookoutKit
import SwiftUI

/// Detail page for system monitoring: one card per metric, each with its own display style.
struct SystemView: View {
    private let columns = [GridItem(.adaptive(minimum: Layout.cardMinWidth), spacing: Layout.gridSpacing)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: Layout.gridSpacing) {
                CPUCard()
                MemoryCard()
                NetworkCard()
                DiskCard()
                SystemInfoCard()
            }
            .padding(Layout.pagePadding)
        }
        .navigationTitle(L10n.Section.system)
    }
}
