import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI

/// Every app with the space it takes, its files elsewhere included, and a button that moves
/// it all to the Trash.
struct UninstallAppsView: View {
    @Environment(Cleaner.self) private var cleaner
    @State private var query = ""
    @State private var opened: String?
    @State private var running = Cleaner.running
    @State private var columns = 4

    var body: some View {
        let shown = cleaner.apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField(L10n.Cleaner.search, text: $query)
                    .textFieldStyle(.roundedBorder)
                if cleaner.appPhase == .start || cleaner.appPhase == .measuring {
                    ProgressView().controlSize(.small)
                    Text(L10n.Cleaner.measuring)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            if !shown.isEmpty {
                let starts = Array(stride(from: 0, to: shown.count, by: columns))
                LazyVStack(spacing: 12) {
                    ForEach(starts, id: \.self) { start in
                        let row = Array(shown[start..<min(start + columns, shown.count)])
                        HStack(spacing: 12) {
                            ForEach(row, id: \.app.id) { app in
                                AppCard(app: app, isOpened: opened == app.app.id) {
                                    opened = opened == app.app.id ? nil : app.app.id
                                }
                            }
                            ForEach(row.count..<columns, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        // Right under its row, so that it is in view.
                        if let app = row.first(where: { $0.app.id == opened }) {
                            AppFiles(app: app, isRunning: app.isOpen(running)).id(app.app.id)
                        }
                    }
                }
            } else if !query.isEmpty {
                Text(L10n.Cleaner.noApps(query)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Int.self) { max(2, Int(($0.size.width + 12) / 172)) } action: { columns = $0 }
        .task(id: cleaner.appRound) { await cleaner.loadApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in running = Cleaner.running }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in running = Cleaner.running }
    }
}

/// One app. A press shows where its files are.
private struct AppCard: View {
    let app: RemovableApp
    let isOpened: Bool
    let toggle: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: toggle) {
            CardContainer(minHeight: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.app.url.path))
                        .resizable()
                        .frame(width: 32, height: 32)
                        .padding(.bottom, 6)
                        .accessibilityHidden(true)
                    Text(app.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text(app.isMeasured ? Formatters.storage(app.bytes) : "…")
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Layout.cardCornerRadius)
                    .strokeBorder(CleanTool.uninstall.tint, lineWidth: isOpened || isHovered ? 1.5 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(app.name)
        .accessibilityHint(L10n.Cleaner.show(app.name))
        .accessibilityAddTraits(isOpened ? .isSelected : [])
    }
}

/// The app and its files, all ticked at first. The app itself always goes.
private struct AppFiles: View {
    let app: RemovableApp
    let isRunning: Bool
    @State private var kept: Set<String> = []
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        CardContainer(minHeight: 0) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name).font(.headline)
                    if app.isMeasured { Text(detail).font(.callout).foregroundStyle(.secondary) }
                }
                Divider()
                FileRow(file: app.app, name: nil, part: .app, isSelected: .constant(true), isMeasured: app.isMeasured)
                    .disabled(true)
                ForEach(app.files.byPart) { file in
                    FileRow(file: file, name: nil, part: FilePart(file.url, library: Cleaner.library), isSelected: goes(file.id), isMeasured: app.isMeasured)
                }
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text(note)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if cleaner.appPhase == .removing(id: app.app.id) { ProgressView().controlSize(.small) }
                    if !app.hasSystemParts {
                        Button(L10n.Cleaner.move(app.name)) { Task { await cleaner.uninstall(app, keeping: kept) } }
                            .buttonStyle(.borderedProminent)
                            .disabled(isRunning || cleaner.appPhase != .ready || cleaner.trash.isWorking || cleaner.isBusy)
                    }
                }
            }
        }
    }

    private func goes(_ path: String) -> Binding<Bool> {
        Binding { !kept.contains(path) } set: { if $0 { kept.remove(path) } else { kept.insert(path) } }
    }

    private var detail: String {
        let size = Formatters.storage(app.app.bytes)
        return app.files.isEmpty
            ? L10n.Cleaner.appOnly(size)
            : L10n.Cleaner.appAndFiles(size, Formatters.storage(app.fileBytes), app.files.count)
    }

    private var note: String {
        if app.hasSystemParts { return L10n.Cleaner.systemParts }
        if isRunning { return L10n.Cleaner.quitFirst }
        return app.mayNeedPassword ? L10n.Cleaner.canRestorePassword : L10n.Cleaner.canRestore
    }
}
