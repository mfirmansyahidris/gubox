import GuBoxClean
import GuBoxKit
import SwiftUI

/// What opens or runs by itself, with a switch for each app. What runs for everyone on this
/// Mac is only shown.
struct StartupView: View {
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        @Bindable var startup = cleaner.startup
        VStack(alignment: .leading, spacing: 14) {
            if !startup.isReady { ProgressView().controlSize(.small) }
            ForEach(StartupItem.Group.allCases, id: \.self) { group in
                let items = startup.items.filter { $0.group == group }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.Cleaner.startupGroup(group.rawValue))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        CardContainer(minHeight: 0) {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(items) { item in
                                    if item != items.first { Divider().padding(.vertical, 8) }
                                    StartupRow(item: item)
                                }
                            }
                        }
                    }
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L10n.Cleaner.startupNote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(L10n.Cleaner.openSettings) { Cleaner.openLoginItems() }
                    .buttonStyle(.link)
            }
            .font(.callout)
        }
        .task { await startup.load() }
        .alert(L10n.Cleaner.startupRefused(startup.refused ?? ""), isPresented: Binding(get: { startup.refused != nil }, set: { if !$0 { startup.refused = nil } })) {
            Button(L10n.Cleaner.openSettings) { Cleaner.openLoginItems() }
            Button(L10n.Removal.cancel, role: .cancel) {}
        } message: { Text(L10n.Cleaner.startupRefusedDetail) }
    }
}

private struct StartupRow: View {
    let item: StartupItem
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        HStack(spacing: 10) {
            CleanerIcon(symbol: look.symbol, tint: look.tint, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if item.group == .everyone {
                Image(systemName: "lock")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.Cleaner.startupLocked)
            } else {
                Toggle(item.name, isOn: Binding(get: { item.isOn }, set: { isOn in Task { await cleaner.startup.set(item, isOn: isOn) } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .disabled(cleaner.startup.changing.contains(item.id))
            }
        }
        .contentShape(Rectangle())
        .help(item.labels.joined(separator: "\n"))
    }

    private var look: (symbol: String, tint: Color) {
        switch item.kind {
        case .login: ("power", Palette.battery)
        case .background: ("gearshape", Palette.cpu)
        case .schedule: ("clock", Palette.download)
        }
    }

    private var detail: String {
        if item.group == .everyone, item.labels.count > 1 { return L10n.Cleaner.startupParts(item.labels.count) }
        let kind = L10n.Cleaner.startupKind(item.kind.rawValue)
        return item.isRunning ? L10n.Cleaner.startupRunning(kind) : kind
    }
}
