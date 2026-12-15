import LookoutKit
import SwiftUI

struct SidebarView: View {
    @Binding var selection: AppSection?

    var body: some View {
        List(selection: $selection) {
            Section(L10n.Sidebar.features) {
                ForEach(AppSection.features) { section in
                    row(for: section)
                }
            }
            Section {
                row(for: .settings)
            }
        }
        .listStyle(.sidebar)
    }

    private func row(for section: AppSection) -> some View {
        NavigationLink(value: section) {
            HStack {
                Label(section.title, systemImage: section.symbol)
                Spacer()
                if !section.isAvailable {
                    SoonBadge()
                }
            }
        }
    }
}

struct SoonBadge: View {
    var body: some View {
        Text(L10n.Sidebar.soon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
    }
}
