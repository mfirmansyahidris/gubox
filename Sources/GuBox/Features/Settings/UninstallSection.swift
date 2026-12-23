import AppKit
import GuBoxKit
import SwiftUI

/// The last part of Settings: takes guBOX and its features off this Mac.
struct UninstallSection: View {
    @State private var showsSheet = false
    private static let command = "brew uninstall --force --cask gubox"
    /// Homebrew keeps its own record of what it installed.
    private static let isFromHomebrew = FileManager.default.fileExists(atPath: "/opt/homebrew/Caskroom/gubox")

    var body: some View {
        Section(L10n.Removal.uninstall) {
            if Self.isFromHomebrew {
                LabeledContent {
                    Button(L10n.Removal.copy, systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Self.command, forType: .string)
                    }
                } label: {
                    Text(L10n.Removal.homebrew)
                    Text(L10n.Removal.homebrewDetail(Self.command))
                        .textSelection(.enabled)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.Removal.section)
                    Text(L10n.Removal.sectionDetail(["guBOX"] + GuBoxFeature.allCases.filter(\.isInstalled).map(\.shortName)))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(L10n.Removal.openConfirm) { showsSheet = true }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            }
            .padding(.vertical, 4)
        }
        .sheet(isPresented: $showsSheet) { UninstallSheet() }
    }
}

/// Asks first, then says how it went. The dashboard itself goes last: it runs on from the
/// Trash until this closes.
private struct UninstallSheet: View {
    private enum Phase: Equatable {
        case confirm, removing, done
        case failed(app: String)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .confirm
    @State private var withData = false
    private let features = GuBoxFeature.allCases.filter(\.isInstalled)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if phase == .confirm || phase == .removing {
                VStack(alignment: .leading, spacing: 8) {
                    app("guBOX", symbol: "wrench.and.screwdriver")
                    ForEach(features, id: \.self) { app($0.appName, symbol: $0.symbol) }
                }
                Toggle(L10n.Removal.alsoData, isOn: $withData)
                    .toggleStyle(.checkbox)
                    .disabled(phase == .removing)
            }
            HStack {
                Spacer()
                switch phase {
                case .confirm, .removing:
                    Button(L10n.Removal.cancel, role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(phase == .removing ? L10n.Removal.uninstalling : L10n.Removal.uninstall) { uninstall() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                case .done:
                    Button(L10n.Removal.close) { Uninstaller.finish(withData: withData) }.keyboardShortcut(.defaultAction)
                case .failed:
                    Button(L10n.Removal.close) { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
            .disabled(phase == .removing)
        }
        .padding(20)
        .frame(width: 380)
        .interactiveDismissDisabled(phase != .confirm)
    }

    private func app(_ name: String, symbol: String) -> some View {
        Label {
            Text(name)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
        }
    }

    private var title: String {
        switch phase {
        case .confirm, .removing: L10n.Removal.confirmTitle
        case .done: L10n.Removal.done
        case .failed: L10n.Removal.notDone
        }
    }

    private var detail: String {
        switch phase {
        case .confirm, .removing: L10n.Removal.confirmDetail
        case .done: withData ? L10n.Removal.dataTrashed : L10n.Removal.dataKept
        case .failed(let app): L10n.Removal.notDoneDetail(app)
        }
    }

    private func uninstall() {
        phase = .removing
        Task {
            do {
                try await Uninstaller.uninstallAll(withData: withData)
                phase = .done
            } catch {
                phase = .failed(app: (error as? Uninstaller.Failure)?.app ?? "guBOX")
            }
        }
    }
}
