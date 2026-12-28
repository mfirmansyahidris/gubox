import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI

/// The Cleaner page: its tools, or the one that is open. What was moved to the Trash
/// can be put back from here.
struct CleanerView: View {
    @Environment(Cleaner.self) private var cleaner
    @State private var tool: CleanTool?
    @State private var hasAccess = Cleaner.hasFullDiskAccess

    var body: some View {
        @Bindable var trash = cleaner.trash
        GeometryReader { window in
            ScrollView {
                if let tool {
                    VStack(alignment: .leading, spacing: 14) {
                        header(tool)
                        if tool.movesFiles, !trash.removals.isEmpty { TrashedCard() }
                        page(tool)
                        if tool.readsLibrary, !hasAccess { access }
                    }
                    .padding(Layout.pagePadding)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                } else {
                    CleanerStart(isWide: window.size.width >= 860) { self.tool = $0 }
                }
            }
        }
        .navigationTitle(L10n.Section.cleaner)
        .onAppear { trash.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasAccess = Cleaner.hasFullDiskAccess
            trash.refresh()
        }
        .alert(trash.problem?.title ?? "", isPresented: Binding(get: { trash.problem != nil }, set: { if !$0 { trash.problem = nil } }), presenting: trash.problem) { problem in
            if problem.needsAutomation {
                Button(L10n.Cleaner.openSettings) { Cleaner.openPrivacySettings("Privacy_Automation") }
                Button(L10n.Removal.cancel, role: .cancel) {}
            }
        } message: { Text($0.detail) }
    }

    private func header(_ tool: CleanTool) -> some View {
        HStack(spacing: 8) {
            Button { self.tool = nil } label: {
                Image(systemName: "chevron.left").frame(width: 16, height: 16)
            }
            .accessibilityLabel(L10n.Cleaner.back)
            .keyboardShortcut("[")
            Text(tool.title).font(.title3.weight(.semibold))
        }
    }

    @ViewBuilder
    private func page(_ tool: CleanTool) -> some View {
        switch tool {
        case .cleanUp: CleanUpView()
        case .uninstall: UninstallAppsView()
        case .startup: StartupView()
        case .largeFiles: LargeFilesView()
        case .duplicates: DuplicatesView()
        case .diskMap: DiskMapView()
        }
    }

    private var access: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(L10n.Cleaner.access, systemImage: "lock")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L10n.Cleaner.openSettings) { Cleaner.openPrivacySettings("Privacy_AllFiles") }
                .buttonStyle(.link)
        }
        .font(.callout)
    }
}

/// What guBOX moved to the Trash, until the Trash is emptied.
struct TrashedCard: View {
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        CardContainer(minHeight: 0) {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: L10n.Cleaner.inTrash, symbol: "trash", tint: .secondary)
                ForEach(cleaner.trash.removals) { removal in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(removal.name).lineLimit(1)
                            Text(removal.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Formatters.storage(removal.bytes))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Button(L10n.Cleaner.restore) { Task { await cleaner.restore(removal) } }
                            .accessibilityLabel(L10n.Cleaner.restoreName(removal.name))
                            .disabled(cleaner.trash.isWorking || cleaner.isBusy)
                    }
                }
            }
        }
    }
}
