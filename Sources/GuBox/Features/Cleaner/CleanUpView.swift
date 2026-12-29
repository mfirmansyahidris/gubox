import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI

/// Where the user is in Clean up. With none of these it shows the kinds.
enum CleanStep: Equatable {
    case files(CleanKind)
    case review

    var title: String {
        switch self {
        case .files(let kind): L10n.Cleaner.title(kind.rawValue)
        case .review: L10n.Cleaner.reviewTitle
        }
    }
}

/// In three steps: the kinds, the files of one kind with a tick for each, and a last look at
/// what was ticked before it moves to the Trash.
struct CleanUpView: View {
    @Binding var steps: [CleanStep]

    var body: some View {
        switch steps.last {
        case nil: CleanKindsPage(steps: $steps)
        case .files(let kind): CleanFilesPage(kind: kind, steps: $steps)
        case .review: CleanReviewPage(steps: $steps)
        }
    }
}

// MARK: - The kinds

private struct CleanKindsPage: View {
    @Binding var steps: [CleanStep]
    @Environment(Cleaner.self) private var cleaner

    private static let rows: [[CleanKind]] = [[.leftovers, .logs, .caches], [.developer, .installers, .backups]]

    var body: some View {
        header
        ForEach(Self.rows, id: \.self) { row in
            HStack(spacing: Layout.gridSpacing) {
                ForEach(row) { kind in
                    CleanKindCard(kind: kind) { steps.append(.files(kind)) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        if !cleaner.groups.isEmpty { ReviewFooter(note: L10n.Cleaner.chooseNote, steps: $steps) }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(cleaner.status).font(.headline)
                if case .moved(_, let failed) = cleaner.phase, !failed.isEmpty {
                    Text(L10n.Cleaner.failed(failed))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if cleaner.isBusy { ProgressView().controlSize(.small) }
            Button(cleaner.phase == .start ? L10n.Cleaner.scan : L10n.Cleaner.scanAgain, systemImage: "arrow.clockwise") {
                Task { await cleaner.scan() }
            }
            .disabled(cleaner.isBusy || cleaner.trash.isWorking)
        }
    }
}

/// One kind: its size, and how many of its files are ticked.
private struct CleanKindCard: View {
    let kind: CleanKind
    let open: () -> Void
    @Environment(Cleaner.self) private var cleaner
    @State private var isHovered = false

    var body: some View {
        let group = cleaner.group(kind)
        let hasItems = group.map { !$0.items.isEmpty || !$0.inUse.isEmpty } ?? false
        Button(action: open) {
            CardContainer(minHeight: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    CleanerIcon(symbol: kind.symbol, tint: kind.tint, size: 32).padding(.bottom, 8)
                    Text(L10n.Cleaner.title(kind.rawValue)).font(.headline)
                    Text(L10n.Cleaner.detail(kind.rawValue))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let group {
                        Spacer(minLength: 8)
                        HStack(alignment: .firstTextBaseline) {
                            Text(hasItems ? Formatters.storage(group.bytes) : L10n.Cleaner.nothing)
                                .font(hasItems ? .headline : .callout)
                                .foregroundStyle(hasItems ? .primary : .secondary)
                            Spacer()
                            if !group.items.isEmpty {
                                Text(chosen(group))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .monospacedDigit()
                    }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Layout.cardCornerRadius)
                    .strokeBorder(kind.tint, lineWidth: isHovered && hasItems ? 1.5 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!hasItems || cleaner.isBusy)
        .onHover { isHovered = $0 }
    }

    private func chosen(_ group: CleanGroup) -> String {
        let paths = group.items.flatMap(\.urls).map(\.path), count = paths.count { cleaner.chosen.contains($0) }
        return count == 0 ? L10n.Cleaner.noneChosen : L10n.Cleaner.chosen(count, paths.count)
    }
}

// MARK: - The files of one kind

private struct CleanFilesPage: View {
    let kind: CleanKind
    @Binding var steps: [CleanStep]
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        if let group = cleaner.group(kind) {
            if !group.items.isEmpty {
                Text(L10n.Cleaner.files(group.items.reduce(0) { $0 + $1.urls.count }, Formatters.storage(group.bytes)))
                    .foregroundStyle(.secondary)
                CardContainer(minHeight: 0) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(group.items) { item in
                            if item.id != group.items.first?.id { Divider().padding(.vertical, 8) }
                            CleanItemRows(item: item, showsParts: kind == .leftovers)
                        }
                    }
                }
            }
            if !group.inUse.isEmpty {
                Text(L10n.Cleaner.inUse(group.inUse.map(\.name), Formatters.storage(group.inUse.reduce(0) { $0 + $1.bytes })))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ReviewFooter(note: L10n.Cleaner.finderNote, steps: $steps)
        }
    }
}

/// The files of one app, each with a tick, and one tick for all of them.
private struct CleanItemRows: View {
    let item: CleanItem
    /// Whether a file is data, a cache or settings. Of a kind such as Logs all are the same.
    let showsParts: Bool
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        @Bindable var cleaner = cleaner
        let files = item.files
        if files.count == 1 {
            FileRow(file: files[0], name: item.name, part: showsParts ? FilePart(files[0].url, library: Cleaner.library) : nil, isSelected: $cleaner.chosen.contains(files[0].id))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Toggle(sources: files.map { $cleaner.chosen.contains($0.id) }, isOn: \.self) { Text(item.name) }
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                    Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(Formatters.storage(item.bytes)).fontWeight(.medium).monospacedDigit()
                }
                ForEach(showsParts ? files.byPart : files) { file in
                    FileRow(file: file, name: nil, part: showsParts ? FilePart(file.url, library: Cleaner.library) : nil, isSelected: $cleaner.chosen.contains(file.id))
                        .padding(.leading, 26)
                }
            }
        }
    }
}

// MARK: - The last look

private struct CleanReviewPage: View {
    @Binding var steps: [CleanStep]
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        let groups = cleaner.chosenGroups, bytes = cleaner.selectedBytes
        Text(L10n.Cleaner.files(groups.reduce(0) { $0 + $1.items.reduce(0) { $0 + $1.urls.count } }, Formatters.storage(bytes)))
            .foregroundStyle(.secondary)
        ForEach(groups) { group in
            CardContainer(minHeight: 0) {
                LazyVStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        CleanerIcon(symbol: group.kind.symbol, tint: group.kind.tint, size: 28)
                        Text(L10n.Cleaner.title(group.kind.rawValue)).font(.headline)
                        Spacer()
                        Text(Formatters.storage(group.bytes)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    ForEach(group.items) { item in
                        ForEach(item.files) { file in
                            Divider()
                            FileRow(file: file, name: item.name, part: group.kind == .leftovers ? FilePart(file.url, library: Cleaner.library) : nil, isSelected: nil)
                        }
                    }
                }
            }
        }
        HStack {
            Text(L10n.Cleaner.canRestoreAll)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(bytes == 0 ? L10n.Cleaner.nothingSelected : L10n.Cleaner.move(Formatters.storage(bytes))) {
                steps = []
                Task { await cleaner.moveToTrash() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(cleaner.isBusy || cleaner.trash.isWorking || bytes == 0)
        }
    }
}

// MARK: - Parts

private struct ReviewFooter: View {
    let note: String
    @Binding var steps: [CleanStep]
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        let bytes = cleaner.selectedBytes
        HStack {
            Text(note)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(bytes == 0 ? L10n.Cleaner.nothingSelected : L10n.Cleaner.review(Formatters.storage(bytes))) { steps.append(.review) }
                .buttonStyle(.borderedProminent)
                .disabled(cleaner.isBusy || cleaner.trash.isWorking || bytes == 0)
        }
    }
}

/// A file with its place and size, and a tick when it can be chosen. A right-click shows it
/// in Finder.
struct FileRow: View {
    let file: SizedFile
    /// The app or file it belongs to, when nothing above says so.
    let name: String?
    let part: FilePart?
    /// Nil when there is nothing to choose.
    let isSelected: Binding<Bool>?
    var isMeasured = true

    var body: some View {
        let place = (file.url.path as NSString).abbreviatingWithTildeInPath
        HStack(spacing: 10) {
            if let isSelected {
                Toggle(place, isOn: isSelected)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
            }
            if let name { Text(name).lineLimit(1).truncationMode(.middle).layoutPriority(1) }
            if let part {
                Label(L10n.Cleaner.part(part.rawValue), systemImage: part.symbol)
                    .foregroundStyle(name == nil ? .primary : .secondary)
                    .fixedSize()
            }
            Text(place)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(place)
            Spacer(minLength: 0)
            if isMeasured { Text(Formatters.storage(file.bytes)).monospacedDigit().fixedSize() }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button(L10n.Cleaner.showInFinder) { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
        }
    }
}

extension [SizedFile] {
    /// App data first, settings last, and the largest first in each.
    var byPart: [SizedFile] {
        let parts = Dictionary(grouping: self) { FilePart($0.url, library: Cleaner.library) }
        return FilePart.allCases.flatMap { parts[$0] ?? [] }
    }
}

extension FilePart {
    var symbol: String {
        switch self {
        case .app: "app"
        case .data: "cylinder.split.1x2"
        case .caches: "square.stack.3d.up"
        case .logs: "doc.text"
        case .settings: "gearshape"
        }
    }
}

extension CleanKind {
    var symbol: String {
        switch self {
        case .leftovers: "app.dashed"
        case .logs: "doc.text"
        case .caches: "square.stack.3d.up"
        case .developer: "hammer"
        case .installers: "shippingbox"
        case .backups: "iphone"
        }
    }

    var tint: Color {
        switch self {
        case .leftovers: Palette.cpuSystem
        case .logs: Palette.cpu
        case .caches: Palette.memory
        case .developer: Palette.battery
        case .installers: Palette.memoryCompressed
        case .backups: Palette.download
        }
    }
}
