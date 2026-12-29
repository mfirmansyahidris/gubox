import AppKit
import GuBoxKit
import SwiftUI

/// The MCP page: whether agents may use guBOX, which ones, and a switch for each thing it can use.
struct AgentView: View {
    @State private var model = AgentPageModel()
    @State private var hasCopied = false
    @Environment(FeatureCatalog.self) private var catalog

    var body: some View {
        Form {
            Section {
                access
            }
            Section(L10n.Agent.agents) {
                ForEach(AgentApp.allCases.filter { model.agents[$0] != nil }) { row($0) }
                HStack(spacing: 12) {
                    CleanerIcon(symbol: "ellipsis", tint: .gray, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Agent.others)
                        Text(L10n.Agent.othersDetail).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(hasCopied ? L10n.Agent.copied : L10n.Agent.copySetup, action: copySetup)
                }
            }
            .disabled(!model.isOn)
            Section {
                ForEach(AgentTool.allCases.filter(\.needsNotch)) { row($0).disabled(!hasNotch || !model.isOn) }
            } header: {
                HStack {
                    Text(L10n.Agent.inNotch)
                    Spacer()
                    if !hasNotch {
                        Button(L10n.Agent.addNotch) { catalog.add([.island]) }
                            .disabled(!catalog.canAdd(.island))
                    }
                }
            } footer: {
                if let error = catalog.addErrors[.island] { Text(error).foregroundStyle(.red) }
            }
            Section(L10n.Agent.readOnly) {
                ForEach(AgentTool.allCases.filter { !$0.needsNotch }) { row($0).disabled(!model.isOn) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.Section.agent)
        .task { await model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }
        }
    }

    private var hasNotch: Bool { catalog.isInstalled(.island) }

    private var access: some View {
        HStack(spacing: 12) {
            CleanerIcon(symbol: "powerplug", tint: .purple, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.Agent.access).fontWeight(.medium)
                Text(status).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(L10n.Agent.access, isOn: Binding { model.isOn } set: { model.setOn($0) })
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }

    private var status: String {
        guard model.isOn else { return L10n.Agent.off }
        return model.addedCount == 0 ? L10n.Agent.onForNone : L10n.Agent.on(model.addedCount)
    }

    private func row(_ app: AgentApp) -> some View {
        HStack(spacing: 12) {
            CleanerIcon(symbol: app.symbol, tint: app.tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.title)
                Text(detail(app)).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if model.working.contains(app) {
                ProgressView().controlSize(.small)
            } else if model.agents[app] == .added {
                Button(L10n.Agent.remove) { Task { await model.remove(app) } }
            } else {
                Button(L10n.Agent.add) { Task { await model.add(app) } }
            }
        }
    }

    private func detail(_ app: AgentApp) -> String {
        if model.failed.contains(app) { return L10n.Agent.failed }
        return switch model.agents[app] {
        case .added: L10n.Agent.added
        case .otherCopy: L10n.Agent.otherCopy
        case .notAdded, nil: app == .codex ? L10n.Agent.notAddedCodex : L10n.Agent.notAdded
        }
    }

    private func row(_ tool: AgentTool) -> some View {
        HStack(spacing: 12) {
            CleanerIcon(symbol: tool.symbol, tint: tool.tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(tool.title)
                Text(tool.detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(tool.title, isOn: Binding { model.tools.contains(tool) && (hasNotch || !tool.needsNotch) } set: { model.set(tool, $0) })
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }

    private func copySetup() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AgentRegistration.setup, forType: .string)
        hasCopied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            hasCopied = false
        }
    }
}

private extension AgentApp {
    var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }

    var symbol: String {
        switch self {
        case .claude: "terminal"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .antigravity: "paperplane"
        }
    }

    var tint: Color {
        switch self {
        case .claude: .orange
        case .codex: .teal
        case .antigravity: .blue
        }
    }
}

private extension AgentTool {
    var title: String {
        switch self {
        case .alert: L10n.Agent.alert
        case .question: L10n.Agent.question
        case .shelf: L10n.Agent.shelf
        case .awake: L10n.Agent.awake
        case .figures: L10n.Agent.figures
        case .disk: L10n.Agent.disk
        case .connections: L10n.Agent.connections
        }
    }

    var detail: String {
        switch self {
        case .alert: L10n.Agent.alertDetail
        case .question: L10n.Agent.questionDetail
        case .shelf: L10n.Agent.shelfDetail
        case .awake: L10n.Agent.awakeDetail
        case .figures: L10n.Agent.figuresDetail
        case .disk: L10n.Agent.diskDetail
        case .connections: L10n.Agent.connectionsDetail
        }
    }

    var symbol: String {
        switch self {
        case .alert: "bell"
        case .question: "questionmark.bubble"
        case .shelf: "tray"
        case .awake: "cup.and.saucer"
        case .figures: "gauge.with.dots.needle.50percent"
        case .disk: "chart.bar"
        case .connections: "network"
        }
    }

    var tint: Color {
        switch self {
        case .alert: .blue
        case .question: .pink
        case .shelf: .orange
        case .awake: .yellow
        case .figures: .teal
        case .disk: .green
        case .connections: .red
        }
    }
}
