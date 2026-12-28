import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI

/// Everything in the Trash with a reason: first what can go for good, then what is worth a
/// look. A button deletes the ticked ones.
struct TrashReviewView: View {
    let hasAccess: Bool
    @Environment(Cleaner.self) private var cleaner
    @State private var asksToDelete = false

    var body: some View {
        let review = cleaner.trashReview
        VStack(alignment: .leading, spacing: 14) {
            if !hasAccess {
                access
            } else if !review.isReady {
                ProgressView().controlSize(.small)
            } else if review.items.isEmpty {
                Text(L10n.Cleaner.trashEmpty).foregroundStyle(.secondary)
            } else {
                Text(L10n.Cleaner.items(review.items.count, size(review.items))).foregroundStyle(.secondary)
                card(L10n.Cleaner.trashGo, review.suggested)
                card(L10n.Cleaner.trashLook, review.others)
                footer(review.selected)
            }
        }
        .task(id: [review.round, hasAccess ? 1 : 0]) {
            if hasAccess { await review.load(removals: cleaner.trash.removals) }
        }
    }

    private func size(_ items: [TrashItem]) -> String { Formatters.storage(items.reduce(0) { $0 + $1.bytes }) }

    @ViewBuilder
    private func card(_ title: String, _ items: [TrashItem]) -> some View {
        @Bindable var review = cleaner.trashReview
        if !items.isEmpty {
            CardContainer(minHeight: 0) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(title).font(.headline)
                        Spacer()
                        Text(size(items))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        Divider().padding(.vertical, 8)
                        TrashItemRow(item: item, isSelected: $review.selection.contains(item.id))
                    }
                }
            }
        }
    }

    private func footer(_ items: [TrashItem]) -> some View {
        HStack {
            Text(L10n.Cleaner.trashRest)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            if cleaner.trash.isWorking { ProgressView().controlSize(.small) }
            Button(items.isEmpty ? L10n.Cleaner.nothingSelected : L10n.Cleaner.trashDelete(L10n.Cleaner.itemCount(items.count))) { asksToDelete = true }
                .buttonStyle(.borderedProminent)
                .disabled(items.isEmpty || cleaner.isBusy || cleaner.trash.isWorking)
        }
        .alert(L10n.Cleaner.deleteTitle(L10n.Cleaner.itemCount(items.count)), isPresented: $asksToDelete) {
            Button(L10n.Cleaner.deleteConfirm, role: .destructive) { Task { await cleaner.erase(items) } }
            Button(L10n.Removal.cancel, role: .cancel) {}
        } message: { Text(L10n.Cleaner.trashDeleteDetail(size(items))) }
    }

    private var access: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(L10n.Cleaner.trashAccess, systemImage: "lock")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L10n.Cleaner.openSettings) { Cleaner.openPrivacySettings("Privacy_AllFiles") }
        }
    }
}

/// A tick, what it is, why it can go or not, its size and a button that shows it in Finder.
private struct TrashItemRow: View {
    let item: TrashItem
    let isSelected: Binding<Bool>

    var body: some View {
        HStack(spacing: 10) {
            Toggle(item.name, isOn: isSelected)
                .toggleStyle(.checkbox)
                .labelsHidden()
            CleanerIcon(symbol: look.symbol, tint: look.tint, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .help(reason)
            Spacer()
            Text(Formatters.storage(item.bytes)).monospacedDigit()
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help(L10n.Cleaner.showInFinder)
                .accessibilityLabel(L10n.Cleaner.showInFinderName(item.name))
        }
    }

    private var reason: String {
        let date = item.date.formatted(.relative(presentation: .named))
        return switch item.reason {
        case .installer(let app): L10n.Cleaner.trashInstaller(app)
        case .copy(let url): L10n.Cleaner.trashCopy((url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
        case .installedApp: L10n.Cleaner.trashInstalledApp
        case .unfinishedDownload: L10n.Cleaner.trashUnfinished
        case .madeAgain: L10n.Cleaner.trashMadeAgain
        case .removed: L10n.Cleaner.trashRemoved(date)
        case .onlyOne: L10n.Cleaner.trashOnlyOne(date)
        case .other: L10n.Cleaner.trashOther(date)
        }
    }

    private var look: (symbol: String, tint: Color) {
        switch item.reason {
        case .installer: ("shippingbox", Palette.memoryCompressed)
        case .copy: ("doc.on.doc", Palette.cpu)
        case .installedApp, .removed: ("xmark.app", Palette.cpuSystem)
        case .unfinishedDownload: ("arrow.down.circle", Palette.download)
        case .madeAgain: ("hammer", Palette.battery)
        case .onlyOne: ("doc", .secondary)
        case .other: (item.url.pathExtension == "app" ? "xmark.app" : "folder", .secondary)
        }
    }
}
