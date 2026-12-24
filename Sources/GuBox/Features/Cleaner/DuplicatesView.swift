import GuBoxClean
import GuBoxKit
import SwiftUI

/// Files that hold exactly the same, together, with the one that stays on top.
struct DuplicatesView: View {
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        @Bindable var files = cleaner.duplicates
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if files.isReady {
                    Text(files.groups.isEmpty ? L10n.Cleaner.nothing : L10n.Cleaner.copies(files.copies.count, Formatters.storage(files.copies.reduce(0) { $0 + $1.bytes })))
                } else {
                    ProgressView().controlSize(.small)
                    Text(L10n.Cleaner.comparing)
                }
            }
            .foregroundStyle(.secondary)
            UnreadFolders(names: files.unread)
            if !files.groups.isEmpty {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(files.groups) { group in
                        CardContainer(minHeight: 0) {
                            VStack(alignment: .leading, spacing: 8) {
                                UserFileRow(file: group.kept, detail: UserFileRow.place(group.kept), isSelected: nil)
                                ForEach(group.copies) { file in
                                    Divider()
                                    UserFileRow(file: file, detail: UserFileRow.place(file), isSelected: $files.selection.contains(file.id))
                                }
                            }
                        }
                    }
                }
                MoveFilesFooter(files: files.selected, check: files.removable) { files.reload() }
            }
        }
        .task(id: files.round) { await files.load() }
    }
}
