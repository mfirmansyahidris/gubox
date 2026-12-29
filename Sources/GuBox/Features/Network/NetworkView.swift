import AppKit
import GuBoxKit
import GuBoxNetwork
import SwiftUI
import UniformTypeIdentifiers

/// The Network page: a log of what one app (Apps) or every app (Log) connects to.
struct NetworkView: View {
    @Environment(NetworkRecorder.self) private var recorder

    var body: some View {
        @Bindable var recorder = recorder
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker(L10n.NetworkAnalyzer.title, selection: $recorder.mode) {
                    ForEach(NetworkRecorder.Mode.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .disabled(recorder.isRecording || recorder.isStarting)
                Spacer()
                Button(L10n.NetworkAnalyzer.clear) { recorder.clear() }
                    .disabled(recorder.log.entries.isEmpty)
                Button {
                    recorder.isRecording ? recorder.stop() : recorder.record()
                } label: {
                    Label(recorder.isRecording ? L10n.NetworkAnalyzer.stop : L10n.NetworkAnalyzer.record,
                          systemImage: recorder.isRecording ? "stop.fill" : "record.circle")
                }
                .disabled(recorder.isStarting || recorder.isAsking)
                .keyboardShortcut("r")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            explanation
            Divider()
            NetworkFilterBar(recorder: recorder)
            Divider()
            ZStack {
                NetworkLogTable(model: recorder)
                if recorder.visible.isEmpty {
                    Text(emptyText).foregroundStyle(.secondary)
                }
            }
            Divider()
            footer
        }
        .navigationTitle(L10n.NetworkAnalyzer.title)
        .task {
            while !Task.isCancelled {
                recorder.updateThreats()
                try? await Task.sleep(for: .seconds(600), tolerance: .seconds(60))
            }
        }
    }

    private var emptyText: String {
        if recorder.filter.suspiciousOnly, recorder.threats == nil { return L10n.NetworkAnalyzer.needsList }
        if !recorder.log.entries.isEmpty { return L10n.NetworkAnalyzer.noMatches }
        guard recorder.isRecording else { return L10n.NetworkAnalyzer.pressRecord }
        return recorder.mode == .log ? L10n.NetworkAnalyzer.waitingLog : L10n.NetworkAnalyzer.waitingApps(recorder.target.name)
    }

    private var explanation: some View {
        HStack(spacing: 8) {
            Text(recorder.message ?? (recorder.mode == .log ? logText : appsText))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if recorder.isAsking {
                Button(L10n.Removal.cancel) { recorder.cancelAsking() }
                Button(L10n.NetworkAnalyzer.changeAndRecord) { recorder.start() }
            } else if recorder.mode == .apps, recorder.target == .claudeCode, !recorder.isRecording, !recorder.isStarting {
                Button(L10n.NetworkAnalyzer.changeFolder, action: chooseFolder)
            }
        }
        .controlSize(.small)
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 36)
    }

    private var appsText: String {
        if recorder.isRecording { return L10n.NetworkAnalyzer.appsRecording(recorder.target.name) }
        guard recorder.target == .claudeCode else { return L10n.NetworkAnalyzer.appsIdle(recorder.target.name) }
        return L10n.NetworkAnalyzer.claudeIdle((recorder.folder.path as NSString).abbreviatingWithTildeInPath)
    }

    private var logText: String {
        if recorder.isAsking { return L10n.NetworkAnalyzer.logAsking }
        if recorder.isStarting { return L10n.NetworkAnalyzer.logStarting }
        return recorder.isRecording ? L10n.NetworkAnalyzer.logRecording : L10n.NetworkAnalyzer.logIdle
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(details)
                .textSelection(.enabled)
                .lineLimit(3)
            if let id = recorder.selection, recorder.log[id: id]?.isSuspicious == true {
                Text(L10n.NetworkAnalyzer.reported).foregroundStyle(.red)
            }
            HStack(spacing: 16) {
                Text(recorder.isRecording ? L10n.NetworkAnalyzer.recording : L10n.NetworkAnalyzer.notRecording)
                Text(L10n.NetworkAnalyzer.lines(recorder.visible.count, recorder.log.entries.count)).monospacedDigit()
                Spacer(minLength: 0)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var details: String {
        guard let id = recorder.selection, let entry = recorder.log[id: id] else { return L10n.NetworkAnalyzer.selectLine }
        var parts = [entry.url, L10n.NetworkAnalyzer.port(entry.address, entry.port)]
        if entry.method == nil, entry.failure == nil { parts.append(L10n.NetworkAnalyzer.noDetails) }
        if entry.method != nil || entry.size > 0 { parts.append(Formatters.storage(UInt64(entry.size))) }
        if let failure = entry.failure { parts.append(failure) }
        return parts.joined(separator: "  ·  ")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = recorder.folder
        panel.prompt = L10n.NetworkAnalyzer.choose
        if panel.runModal() == .OK, let url = panel.url { recorder.chooseFolder(url) }
    }
}

private struct NetworkFilterBar: View {
    @Bindable var recorder: NetworkRecorder

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                field(L10n.NetworkAnalyzer.app) { appChoice }.frame(width: 130, alignment: .leading)
                field(L10n.NetworkAnalyzer.domain) { TextField("github.com", text: $recorder.filter.url).help(L10n.NetworkAnalyzer.domainHelp) }
                field(L10n.NetworkAnalyzer.address) { TextField("160.79.", text: $recorder.filter.address) }.frame(width: 100)
                field(L10n.NetworkAnalyzer.portTitle) { TextField("443", text: $recorder.filter.port) }.frame(width: 50)
                field(L10n.NetworkAnalyzer.time) {
                    Picker(L10n.NetworkAnalyzer.time, selection: $recorder.filter.seconds) {
                        Text(L10n.NetworkAnalyzer.wholeRecording).tag(TimeInterval?.none)
                        Text(L10n.NetworkAnalyzer.lastSeconds).tag(TimeInterval?.some(5))
                        Text(L10n.NetworkAnalyzer.lastMinute).tag(TimeInterval?.some(60))
                    }
                    .labelsHidden()
                }
                .frame(width: 140)
            }
            HStack(spacing: 6) {
                // Log sees connections only; their requests stay encrypted.
                if recorder.mode == .apps {
                    ForEach(EntryFilter.Kind.allCases, id: \.self) { kind in
                        Toggle(title(of: kind), isOn: Binding(
                            get: { recorder.filter.kinds.contains(kind) },
                            set: { if $0 { recorder.filter.kinds.insert(kind) } else { recorder.filter.kinds.remove(kind) } }))
                    }
                }
                Toggle(L10n.NetworkAnalyzer.errors, isOn: $recorder.filter.errorsOnly)
                Toggle(L10n.NetworkAnalyzer.newDomain, isOn: $recorder.filter.newHostsOnly)
                Toggle(isOn: $recorder.filter.suspiciousOnly) {
                    Label(recorder.suspicious.isEmpty ? L10n.NetworkAnalyzer.suspicious : L10n.NetworkAnalyzer.suspiciousCount(recorder.suspicious.count),
                          systemImage: "exclamationmark.triangle")
                }
                Spacer()
                Button(L10n.NetworkAnalyzer.resetFilters) { recorder.filter = EntryFilter() }
            }
            .toggleStyle(.button)
        }
        .controlSize(.small)
        .textFieldStyle(.roundedBorder)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var appChoice: some View {
        if recorder.mode == .log {
            Picker(L10n.NetworkAnalyzer.app, selection: $recorder.filter.process) {
                Text(L10n.NetworkAnalyzer.allApps).tag(String?.none)
                ForEach(processes, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .labelsHidden()
        } else {
            Menu(recorder.target.name) {
                Button(L10n.NetworkAnalyzer.claudeCode) { recorder.target = .claudeCode }
                Divider()
                Button(L10n.NetworkAnalyzer.chooseApp, action: chooseApp)
            }
            .disabled(recorder.isRecording || recorder.isStarting)
        }
    }

    /// The chosen one stays listed after a new recording started without it.
    private var processes: [String] {
        recorder.processes.union(recorder.filter.process.map { [$0] } ?? [])
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private func title(of kind: EntryFilter.Kind) -> String {
        switch kind {
        case .get, .post: kind.rawValue
        case .other: L10n.NetworkAnalyzer.other
        case .connection: L10n.NetworkAnalyzer.connection
        }
    }

    private func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            content().accessibilityLabel(title)
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = L10n.NetworkAnalyzer.choose
        if panel.runModal() == .OK, let url = panel.url { recorder.target = .app(url) }
    }
}
