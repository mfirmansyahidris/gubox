import AppKit
import GuBoxKit
import SwiftUI

/// Which guBOX this is, who makes it, and where to send feedback.
struct AboutView: View {
    @Environment(UpdateCenter.self) private var updates
    @Environment(SystemMonitor.self) private var monitor
    @Environment(\.openURL) private var openURL
    @State private var showsLicense = false

    private static let repository = URL(string: "https://github.com/mfirmansyahidris/gubox")!
    /// Where Send feedback writes to.
    private static let feedbackAddress = "mfirmansyah.idris@gmail.com"

    var body: some View {
        Form {
            Section {
                LabeledContent(L10n.Updates.whatsNew) {
                    Link(L10n.About.releaseNotes, destination: Self.repository.appending(path: "releases"))
                }
                LabeledContent(L10n.About.sourceCode) {
                    Link("GitHub", destination: Self.repository)
                }
                LabeledContent(L10n.About.license) {
                    Link("MIT License", destination: Self.repository.appending(path: "blob/main/LICENSE"))
                }
            } header: {
                header
            }

            Section {
                LabeledContent {
                    Button(L10n.About.copyDetails, systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(details, forType: .string)
                    }
                } label: {
                    Text(L10n.About.details)
                    Text(details)
                        .textSelection(.enabled)
                }
            } footer: {
                Text(L10n.About.privacy)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent {
                    Button(L10n.About.viewLicense) { showsLicense = true }
                } label: {
                    Text("SwiftTerm")
                    Text(L10n.About.swiftTerm)
                }
            } header: {
                Text(L10n.About.acknowledgements)
            } footer: {
                Text(L10n.About.copyright)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showsLicense) { LicenseSheet() }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text(L10n.App.name)
                .font(.title.weight(.semibold))
            Text(L10n.About.tagline)
                .foregroundStyle(.secondary)
            Text([L10n.Updates.version(updates.version), updates.statusText].compactMap(\.self).joined(separator: " · "))
                .foregroundStyle(.secondary)
            Text(L10n.About.madeBy)
                .padding(.top, 6)
            HStack {
                Button(L10n.About.checkForUpdates) { Task { await updates.check() } }
                    .disabled(!updates.isEnabled)
                Button(L10n.About.sendFeedback, action: sendFeedback)
            }
            .padding(.top, 8)
        }
        .font(.body)
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    /// What a problem report needs: "guBOX 0.1.0, macOS 15.2, Mac16,1".
    private var details: String {
        ["\(L10n.App.name) \(updates.version)", "macOS \(monitor.info.osVersion)", monitor.info.modelIdentifier]
            .joined(separator: ", ")
    }

    private func sendFeedback() {
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = Self.feedbackAddress
        mail.queryItems = [URLQueryItem(name: "subject", value: L10n.About.feedbackSubject)]
        if let url = mail.url { openURL(url) }
    }
}

/// SwiftTerm's licence asks to be included with every copy.
private struct LicenseSheet: View {
    @Environment(\.dismiss) private var dismiss

    private static let text = ResourceBundle.current.url(forResource: "SwiftTerm-LICENSE", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("SwiftTerm")
                .font(.headline)
            ScrollView {
                Text(Self.text)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button(L10n.About.done) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480, height: 420)
    }
}
