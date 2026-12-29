import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI
import UniformTypeIdentifiers

/// Big files, with how long ago each was opened, and a button that moves the ticked ones to
/// the Trash.
struct LargeFilesView: View {
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        @Bindable var files = cleaner.largeFiles
        let shown = files.shown
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if files.isReady {
                    Text(L10n.Cleaner.files(shown.count, Formatters.storage(shown.reduce(0) { $0 + $1.bytes }))).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Picker(L10n.Cleaner.size, selection: $files.size) {
                    ForEach(LargeFiles.Size.allCases, id: \.self) { Text(L10n.Cleaner.orMore(Formatters.storage(UInt64($0.rawValue)))).tag($0) }
                }
                Picker(L10n.Cleaner.lastOpened, selection: $files.age) {
                    ForEach(LargeFiles.Age.allCases, id: \.self) { Text(L10n.Cleaner.age($0.rawValue)).tag($0) }
                }
            }
            .labelsHidden()
            .fixedSize(horizontal: false, vertical: true)
            UnreadFolders(names: files.unread)
            if !shown.isEmpty {
                CardContainer(minHeight: 0) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(shown) { file in
                            if file != shown.first { Divider().padding(.vertical, 8) }
                            UserFileRow(file: file, detail: detail(file), isSelected: $files.selection.contains(file.id))
                        }
                    }
                }
                MoveFilesFooter(files: files.selected) { files.reload() }
            } else if files.isReady {
                Text(L10n.Cleaner.nothing).foregroundStyle(.secondary)
            }
        }
        .task(id: files.round) { await files.load() }
    }

    private func detail(_ file: UserFile) -> String {
        L10n.Cleaner.opened(UserFileRow.place(file), file.lastUsed.formatted(.relative(presentation: .named)))
    }
}

/// A tick, a file, its size and a button that shows it in Finder.
struct UserFileRow: View {
    let file: UserFile
    let detail: String
    /// Nil for a file that stays.
    let isSelected: Binding<Bool>?

    var body: some View {
        HStack(spacing: 10) {
            if let isSelected {
                Toggle(file.name, isOn: isSelected)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
            } else {
                Image(systemName: "checkmark.shield")
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)
            }
            CleanerIcon(symbol: look.symbol, tint: look.tint, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).lineLimit(1).truncationMode(.middle)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(isSelected == nil ? L10n.Cleaner.keep : Formatters.storage(file.bytes))
                .monospacedDigit()
                .foregroundStyle(isSelected == nil ? .secondary : .primary)
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help(L10n.Cleaner.showInFinder)
                .accessibilityLabel(L10n.Cleaner.showInFinderName(file.name))
        }
    }

    private var look: (symbol: String, tint: Color) {
        let type = UTType(filenameExtension: file.url.pathExtension)
        func isA(_ types: UTType...) -> Bool { types.contains { type?.conforms(to: $0) == true } }
        if isA(.movie) { return ("film", Palette.cpuSystem) }
        if isA(.image) { return ("photo", Palette.memory) }
        if isA(.audio) { return ("waveform", Palette.battery) }
        if isA(.diskImage, .archive, .package) { return ("shippingbox", Palette.memoryCompressed) }
        return ("doc", Palette.cpu)
    }

    /// "~/Downloads/Old"
    static func place(_ file: UserFile) -> String {
        (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}

struct MoveFilesFooter: View {
    let files: [UserFile]
    /// Which of them can still go, asked right before they do.
    var check: ([UserFile]) -> [UserFile] = { $0 }
    let done: () -> Void
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        HStack {
            Text(L10n.Cleaner.trashNote)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            if cleaner.trash.isWorking { ProgressView().controlSize(.small) }
            Button(files.isEmpty ? L10n.Cleaner.nothingSelected : L10n.Cleaner.move(Formatters.storage(files.reduce(0) { $0 + $1.bytes }))) {
                Task {
                    await cleaner.moveFiles(files, check: check)
                    done()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(files.isEmpty || cleaner.isBusy || cleaner.trash.isWorking)
        }
    }
}

/// Which folders macOS kept closed, and where to change that.
struct UnreadFolders: View {
    let names: [String]

    var body: some View {
        if !names.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(L10n.Cleaner.unread(names), systemImage: "lock")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(L10n.Cleaner.openSettings) { Cleaner.openPrivacySettings("Privacy_FilesAndFolders") }
                    .buttonStyle(.link)
            }
            .font(.callout)
        }
    }
}

extension Binding<Set<String>> {
    /// Whether the set holds this, as a tick.
    func contains(_ id: String) -> Binding<Bool> {
        Binding<Bool> { wrappedValue.contains(id) } set: { isOn in
            if isOn { wrappedValue.insert(id) } else { wrappedValue.remove(id) }
        }
    }
}
