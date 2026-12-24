import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI

/// The Cleaner page: files that can go, and apps with everything they saved. What was moved
/// to the Trash can be put back from here.
struct CleanerView: View {
    enum Tab: CaseIterable {
        case cleanUp, uninstall

        var title: String {
            switch self {
            case .cleanUp: L10n.Cleaner.cleanUp
            case .uninstall: L10n.Cleaner.uninstall
            }
        }
    }

    @Environment(Cleaner.self) private var cleaner
    @State private var tab = Tab.cleanUp
    @State private var hasAccess = Cleaner.hasFullDiskAccess

    var body: some View {
        @Bindable var trash = cleaner.trash
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker(L10n.Section.cleaner, selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
                .frame(maxWidth: .infinity)

                if !trash.removals.isEmpty { TrashedCard() }
                switch tab {
                case .cleanUp: CleanUpView()
                case .uninstall: UninstallAppsView()
                }
                if !hasAccess { access }
            }
            .padding(Layout.pagePadding)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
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
private struct TrashedCard: View {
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
