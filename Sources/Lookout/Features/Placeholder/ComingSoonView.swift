import LookoutKit
import SwiftUI

/// Shown for features that are listed but not built yet.
struct ComingSoonView: View {
    let section: AppSection

    var body: some View {
        ContentUnavailableView {
            Label(section.title, systemImage: section.symbol)
        } description: {
            Text(section.summary)
        } actions: {
            SoonBadge()
        }
        .navigationTitle(section.title)
    }
}
