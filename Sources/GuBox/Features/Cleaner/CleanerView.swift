import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI

/// The Cleaner page: its tools, or the one that is open. What was moved to the Trash
/// can be put back from here.
struct CleanerView: View {
    @Environment(Cleaner.self) private var cleaner
    @State private var tool: CleanTool?
    @State private var steps: [CleanStep] = []
    @State private var hasAccess = Cleaner.hasFullDiskAccess

    var body: some View {
        @Bindable var trash = cleaner.trash
        ScrollView {
            if let tool {
                VStack(alignment: .leading, spacing: 14) {
                    header(tool)
                    if tool.movesFiles, steps.isEmpty, !trash.removals.isEmpty { TrashedCard() }
                    page(tool)
                    if tool.readsLibrary, steps.isEmpty, !hasAccess { access }
                }
                .padding(Layout.pagePadding)
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            } else {
                CleanerStart { self.tool = $0 }
            }
        }
        .navigationTitle(L10n.Section.cleaner)
        .onAppear { trash.refresh() }
        // What the open step shows is no longer there.
        .onChange(of: cleaner.phase) { if cleaner.phase != .found { steps = [] } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasAccess = Cleaner.hasFullDiskAccess
            trash.refresh()
        }
        .alert(trash.problem?.title ?? "", isPresented: Binding(get: { trash.problem != nil }, set: { if !$0 { trash.problem = nil } }), presenting: trash.problem) { problem in
            if let settings = problem.settings {
                Button(L10n.Cleaner.openSettings) { Cleaner.openPrivacySettings(settings) }
                Button(L10n.Removal.cancel, role: .cancel) {}
            }
        } message: { Text($0.detail) }
    }

    private func header(_ tool: CleanTool) -> some View {
        HStack(spacing: 8) {
            Button { if steps.popLast() == nil { self.tool = nil } } label: {
                Image(systemName: "chevron.left").frame(width: 16, height: 16)
            }
            .accessibilityLabel(steps.isEmpty ? L10n.Cleaner.back : L10n.Cleaner.backStep)
            .keyboardShortcut("[")
            Text(steps.last?.title ?? tool.title).font(.title3.weight(.semibold))
        }
    }

    @ViewBuilder
    private func page(_ tool: CleanTool) -> some View {
        switch tool {
        case .cleanUp: CleanUpView(steps: $steps)
        case .uninstall: UninstallAppsView()
        case .startup: StartupView()
        case .largeFiles: LargeFilesView()
        case .duplicates: DuplicatesView()
        case .diskMap: DiskMapView()
        case .trashReview: TrashReviewView(hasAccess: hasAccess)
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

/// What guBOX moved to the Trash, until the Trash is emptied: back where it was, or gone for good.
struct TrashedCard: View {
    @Environment(Cleaner.self) private var cleaner
    @State private var asked: Removal?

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
                        Group {
                            Button(L10n.Cleaner.restore) { Task { await cleaner.restore(removal) } }
                                .accessibilityLabel(L10n.Cleaner.restoreName(removal.name))
                            Button(L10n.Cleaner.delete) { asked = removal }
                                .accessibilityLabel(L10n.Cleaner.trashDelete(removal.name))
                        }
                        .disabled(cleaner.trash.isWorking || cleaner.isBusy)
                    }
                }
            }
        }
        .alert(L10n.Cleaner.deleteTitle(asked?.name ?? ""), isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), presenting: asked) { removal in
            Button(L10n.Cleaner.deleteConfirm, role: .destructive) { Task { await cleaner.erase(removal) } }
            Button(L10n.Removal.cancel, role: .cancel) {}
        } message: { Text(L10n.Cleaner.trashDeleteDetail(Formatters.storage($0.bytes))) }
    }
}
