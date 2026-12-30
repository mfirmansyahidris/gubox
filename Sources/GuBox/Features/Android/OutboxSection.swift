import AppKit
import GuBoxKit
import SwiftUI

/// On the Android page, below the paired phone: what waits for its app to be opened.
struct OutboxSection: View {
    @State private var items = AndroidOutbox().items()
    @State private var giving: (id: UInt64, percent: Int)?
    @State private var isTarget = false
    /// Copies under way, as those from another disk take a while.
    @State private var adding = 0
    @State private var problem: String?
    @State private var observers: [NSObjectProtocol] = []

    var body: some View {
        Section {
            dropArea
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            ForEach(items, content: row)
        }
        .onAppear {
            observers = [
                GuBoxMessage.androidStatusChanged.observe { _ in load() },
                GuBoxMessage.androidGiving.observe { section in
                    let parts = (section ?? "").split(separator: " ")
                    guard parts.count == 2, let id = UInt64(parts[0]), let percent = Int(parts[1]) else { return }
                    giving = (id, percent)
                }
            ]
            load()
        }
        .onDisappear {
            observers.forEach(DistributedNotificationCenter.default().removeObserver)
            observers = []
        }
    }

    private var dropArea: some View {
        VStack(spacing: 2) {
            Text(L10n.Android.sendDrop).fontWeight(.medium)
            Text(L10n.Android.sendDropDetail).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(L10n.Android.sendChoose, action: choose)
                Button(L10n.Android.sendClipboard, action: sendClipboard)
                if adding > 0 { ProgressView().controlSize(.small) }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(isTarget ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isTarget ? Color.accentColor : Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            add(files)
            return !files.isEmpty
        } isTargeted: { isTarget = $0 }
        .padding(.vertical, 4)
    }

    private func row(_ item: AndroidOutbox.Item) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.isText ? "doc.on.clipboard" : "doc")
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.isText ? L10n.Android.sendText : item.name).lineLimit(1).truncationMode(.middle)
                Text(detail(item)).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Button {
                AndroidOutbox().remove(item.id)
                changed()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(L10n.Android.sendCancel)
            .accessibilityLabel(L10n.Android.sendCancel)
        }
    }

    private func detail(_ item: AndroidOutbox.Item) -> String {
        let state = giving.flatMap { $0.id == item.id ? L10n.Android.sendGiving($0.percent) : nil } ?? L10n.Android.sendWaiting
        return item.isText ? state.prefix(1).uppercased() + state.dropFirst() : "\(Formatters.storage(item.size)), \(state)"
    }

    private func load() {
        items = AndroidOutbox().items()
        if let id = giving?.id, !items.contains(where: { $0.id == id }) { giving = nil }
    }

    private func changed() {
        load()
        AndroidCommand.outbox.send()
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    private func sendClipboard() {
        let board = NSPasteboard.general
        // Files that were copied in Finder also have a text: their names.
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty { return add(files) }
        guard let text = board.string(forType: .string), !text.isEmpty else { return problem = L10n.Android.sendNoText }
        problem = nil
        do { try AndroidOutbox().add(text: text) } catch { problem = L10n.Android.sendFailed(L10n.Android.sendText) }
        changed()
    }

    private func add(_ files: [URL]) {
        guard !files.isEmpty else { return }
        problem = nil
        adding += 1
        Task {
            for file in files {
                do {
                    try await Task.detached { try AndroidOutbox().add(file) }.value
                } catch AndroidOutbox.Failure.folder {
                    problem = L10n.Android.sendFolder
                } catch {
                    problem = L10n.Android.sendFailed(file.lastPathComponent)
                }
                changed()
            }
            adding -= 1
        }
    }
}
