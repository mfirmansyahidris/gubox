import AppKit
import GuBoxKit
import SwiftUI

/// The Android page: the connected phone, and whether it shows in Finder.
struct AndroidView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(FeatureCatalog.self) private var catalog
    @State private var status = AndroidStatus.load()
    @State private var unsent = AndroidUnsent.load()
    @State private var observer: NSObjectProtocol?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                phone
            }
            if unsent.count > 0 {
                Section { unsentFiles }
            }
            PhoneLinkSection()
            Section {
                Toggle(isOn: $settings.androidShowsInFinder) {
                    Text(L10n.Android.showInFinder)
                    Text(L10n.Android.showInFinderDetail)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                StartAtLoginControl(loginItem: catalog.loginItem(for: .android), caption: L10n.Android.startAtLoginCaption)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L10n.Section.android)
        .onAppear {
            observer = GuBoxMessage.androidStatusChanged.observe { _ in load() }
            load()
            AndroidCommand.refresh.send()
        }
        .onDisappear {
            observer.map(DistributedNotificationCenter.default().removeObserver)
            observer = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            AndroidCommand.refresh.send()
        }
    }

    private func load() {
        status = AndroidStatus.load()
        unsent = AndroidUnsent.load()
    }

    private var unsentFiles: some View {
        HStack(spacing: 12) {
            CleanerIcon(symbol: "exclamationmark.triangle", tint: .orange, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(unsent.title).fontWeight(.medium)
                Text(unsent.placeDetail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let folder = unsent.folder {
                Button(L10n.Android.show) { NSWorkspace.shared.open(URL(fileURLWithPath: folder, isDirectory: true)) }
            }
            Button(L10n.Android.dismiss) {
                AndroidUnsent.dismiss()
                unsent = AndroidUnsent()
            }
        }
    }

    private var phone: some View {
        HStack(spacing: 12) {
            CleanerIcon(symbol: "iphone.gen1", tint: status.phone == .ready ? .green : .gray, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if status.phone == .ready, status.total > 0 {
                    ProgressView(value: used, total: Double(status.total))
                        .padding(.top, 4)
                }
            }
            Spacer()
            if let place = status.place {
                Button(L10n.Android.open) { NSWorkspace.shared.open(URL(fileURLWithPath: place, isDirectory: true)) }
                Button(L10n.Android.eject) { AndroidCommand.eject.send() }
            } else if status.phone == .inUse || status.mountFailed {
                Button(L10n.Android.tryAgain) { AndroidCommand.retry.send() }
            }
        }
    }

    private var used: Double { Double(status.total - min(status.free, status.total)) }

    private var title: String {
        switch status.phone {
        case .none: L10n.Android.noPhone
        case .locked: L10n.Android.locked
        case .ready, .inUse: status.name
        }
    }

    private var detail: String {
        if status.ejectFailed { return L10n.Android.ejectFailed }
        if status.mountFailed { return L10n.Android.mountFailed }
        return switch status.phone {
        case .none: L10n.Android.noPhoneDetail
        case .locked: L10n.Android.lockedDetail
        case .inUse: L10n.Android.inUseDetail
        case .ready: L10n.Android.used(Formatters.storage(UInt64(used)), Formatters.storage(status.total))
        }
    }
}
