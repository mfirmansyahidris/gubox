import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI

/// Which folders use the most space. A press opens a folder here. Nothing can be moved or
/// deleted from this page.
struct DiskMapView: View {
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        let map = cleaner.map, entries = map.entries, largest = entries.compactMap(\.bytes).max() ?? 0
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if map.place != .mac {
                    Button { map.back() } label: { Image(systemName: "arrow.up").frame(width: 16, height: 16) }
                        .help(L10n.Cleaner.mapUp)
                        .accessibilityLabel(L10n.Cleaner.mapUp)
                }
                Text(title).font(.headline).lineLimit(1).truncationMode(.middle)
                if !map.isMeasured { ProgressView().controlSize(.small) }
                Spacer()
                if case .folder(let url) = map.place {
                    Button(L10n.Cleaner.showInFinder) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }
            if !entries.isEmpty {
                CardContainer(minHeight: 0) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(entries) { entry in
                            if entry.id != entries.first?.id { Divider().padding(.vertical, 7) }
                            MapRow(entry: entry, largest: largest) { map.open(entry) }
                        }
                    }
                }
            } else if map.isMeasured {
                Text(L10n.Cleaner.nothing).foregroundStyle(.secondary)
            }
            if map.place == .mac, map.isMeasured, let rest {
                Text(L10n.Cleaner.mapRest(Formatters.storage(rest)))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: map.place) { await map.load() }
    }

    private var title: String {
        switch cleaner.map.place {
        case .mac: L10n.Cleaner.mapMac
        case .hidden: L10n.Cleaner.mapHidden
        case .folder(let url): (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    /// Used on the disk, but in none of the lines.
    private var rest: UInt64? {
        guard let disk = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let size = disk[.systemSize] as? UInt64, let free = disk[.systemFreeSize] as? UInt64 else { return nil }
        let shown = cleaner.map.entries.reduce(0) { $0 + ($1.bytes ?? 0) }
        return size - free > shown ? size - free - shown : nil
    }
}

private struct MapRow: View {
    let entry: MapEntry
    let largest: UInt64
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(width: 190, alignment: .leading)
                GeometryReader { place in
                    Capsule().fill(.quaternary)
                    Capsule().fill(.tint).frame(width: place.size.width * share)
                }
                .frame(height: 6)
                .accessibilityHidden(true)
                Text(entry.bytes.map(Formatters.storage) ?? "…")
                    .monospacedDigit()
                    .foregroundStyle(entry.bytes == nil ? .secondary : .primary)
                    .frame(width: 76, alignment: .trailing)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
                    .opacity(canOpen ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .help(entry.url.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "")
    }

    private var share: Double { largest == 0 ? 0 : Double(entry.bytes ?? 0) / Double(largest) }
    private var canOpen: Bool { entry.kind == .folder || entry.kind == .hidden }

    private var name: String {
        switch entry.kind {
        case .hidden: L10n.Cleaner.mapHidden
        case .smaller(let count): L10n.Cleaner.mapSmaller(count)
        case .folder, .file: entry.name
        }
    }
}
