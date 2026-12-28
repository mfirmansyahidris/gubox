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
                CardContainer(minHeight: 0) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(shown, id: \.app.id) { app in
                            if app.app != shown.first?.app { Divider().padding(.vertical, 8) }
                            AppRow(app: app, isOpened: opened == app.app.id, isRunning: app.isOpen(running)) {
                                opened = opened == app.app.id ? nil : app.app.id
                            }
                        }
                    }
                }
            } else if !query.isEmpty {
                Text(L10n.Cleaner.noApps(query)).foregroundStyle(.secondary)
            }
        }
        .task(id: cleaner.appRound) { await cleaner.loadApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in running = Cleaner.running }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in running = Cleaner.running }
    }
}

/// One app. A press shows where its files are.
private struct AppRow: View {
    let app: RemovableApp
    let isOpened: Bool
    let isRunning: Bool
    let toggle: () -> Void
    @Environment(Cleaner.self) private var cleaner
    @State private var asksToDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.app.url.path))
                        .resizable()
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.name).lineLimit(1)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if app.isMeasured { Text(Formatters.storage(app.bytes)).monospacedDigit() }
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpened ? 90 : 0))
                        .frame(width: 16)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.Cleaner.show(app.name))
            if isOpened { files }
        }
    }

    private var detail: String {
        guard app.isMeasured else { return " " }
        let size = Formatters.storage(app.app.bytes)
        return app.files.isEmpty
            ? L10n.Cleaner.appOnly(size)
            : L10n.Cleaner.appAndFiles(size, Formatters.storage(app.fileBytes), app.files.count)
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach([app.app] + app.files) { file in
                HStack {
                    Text((file.url.path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer()
                    if app.isMeasured { Text(Formatters.storage(file.bytes)).monospacedDigit() }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(note).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if cleaner.appPhase == .removing(id: app.app.id) { ProgressView().controlSize(.small) }
                if !app.hasSystemParts {
                    Group {
                        // guBOX may not delete what belongs to macOS or another user.
                        if !app.mayNeedPassword {
                            Button(L10n.Cleaner.delete) { asksToDelete = true }
                        }
                        Button(L10n.Cleaner.move(app.name)) { Task { await cleaner.uninstall(app) } }
                            .buttonStyle(.borderedProminent)
                    }
                    .disabled(isRunning || cleaner.appPhase != .ready || cleaner.trash.isWorking || cleaner.isBusy)
                }
            }
            .padding(.top, 5)
            .alert(L10n.Cleaner.deleteTitle(app.name), isPresented: $asksToDelete) {
                Button(L10n.Cleaner.deleteConfirm, role: .destructive) { Task { await cleaner.uninstall(app, forGood: true) } }
                Button(L10n.Removal.cancel, role: .cancel) {}
            } message: { Text(L10n.Cleaner.deleteDetail(Formatters.storage(app.bytes))) }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.leading, 38)
        .padding(.trailing, 26)
    }

    private var note: String {
        if app.hasSystemParts { return L10n.Cleaner.systemParts }
        if isRunning { return L10n.Cleaner.quitFirst }
        return app.mayNeedPassword ? L10n.Cleaner.canRestorePassword : L10n.Cleaner.canRestore
    }
}
