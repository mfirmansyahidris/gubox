import AppKit
import GuBoxClean
import GuBoxKit
import SwiftUI

/// What can go, by kind, and a button that moves the ticked kinds to the Trash.
struct CleanUpView: View {
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        header
        CardContainer(minHeight: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(CleanKind.allCases) { kind in
                    if kind != CleanKind.allCases.first { Divider().padding(.vertical, 10) }
                    CleanKindRow(kind: kind)
                }
            }
        }
        if !cleaner.groups.isEmpty { footer }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                if case .moved(_, let failed) = cleaner.phase, !failed.isEmpty {
                    Text(L10n.Cleaner.failed(failed))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if cleaner.isBusy { ProgressView().controlSize(.small) }
            Button(cleaner.phase == .start ? L10n.Cleaner.scan : L10n.Cleaner.scanAgain, systemImage: "arrow.clockwise") {
                Task { await cleaner.scan() }
            }
            .disabled(cleaner.isBusy || cleaner.trash.isWorking)
        }
    }

    private var title: String {
        switch cleaner.phase {
        case .start: L10n.Cleaner.intro
        case .scanning: L10n.Cleaner.scanning
        case .found: L10n.Cleaner.found(Formatters.storage(cleaner.foundBytes))
        case .moving: L10n.Cleaner.moving
        case .moved(let bytes, _): L10n.Cleaner.moved(Formatters.storage(bytes))
        }
    }

    private var footer: some View {
        HStack {
            Text(L10n.Cleaner.trashNote)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(moveTitle) { Task { await cleaner.moveToTrash() } }
                .buttonStyle(.borderedProminent)
                .disabled(cleaner.isBusy || cleaner.trash.isWorking || cleaner.selectedBytes == 0)
        }
    }

    private var moveTitle: String {
        let bytes = cleaner.selectedBytes
        return bytes == 0 ? L10n.Cleaner.nothingSelected : L10n.Cleaner.move(Formatters.storage(bytes))
    }
}

/// One kind: a tick, its size, and what is in it.
private struct CleanKindRow: View {
    let kind: CleanKind
    @Environment(Cleaner.self) private var cleaner
    @State private var isOpen = false

    /// The rest are added up as "Other apps". Leftovers are all named.
    private static let shown = 6

    var body: some View {
        let group = cleaner.group(kind)
        let hasItems = group.map { !$0.items.isEmpty || !$0.inUse.isEmpty } ?? false
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle(L10n.Cleaner.title(kind.rawValue), isOn: isSelected)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .disabled(cleaner.isBusy || group?.items.isEmpty == true)
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.Cleaner.title(kind.rawValue))
                    Text(L10n.Cleaner.detail(kind.rawValue))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let group {
                    Text(hasItems ? Formatters.storage(group.bytes) : L10n.Cleaner.nothing)
                        .monospacedDigit()
                        .foregroundStyle(hasItems ? .primary : .secondary)
                }
                Button { isOpen.toggle() } label: {
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L10n.Cleaner.show(L10n.Cleaner.title(kind.rawValue)))
                .opacity(hasItems ? 1 : 0)
                .disabled(!hasItems)
            }
            if isOpen, hasItems, let group { list(group) }
        }
    }

    private func list(_ group: CleanGroup) -> some View {
        let count = kind.namesAll || group.items.count <= Self.shown + 1 ? group.items.count : Self.shown
        let others = group.items.dropFirst(count)
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(group.items.prefix(count)) { item in
                row(item.name, item.bytes, help: item.urls.map { ($0.path as NSString).abbreviatingWithTildeInPath }.joined(separator: "\n"))
            }
            if !others.isEmpty {
                row(L10n.Cleaner.others, others.reduce(0) { $0 + $1.bytes }, help: others.map(\.name).joined(separator: "\n"))
            }
            if !group.inUse.isEmpty {
                Text(L10n.Cleaner.inUse(group.inUse.map(\.name), Formatters.storage(group.inUse.reduce(0) { $0 + $1.bytes })))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.leading, 54)
        .padding(.trailing, 26)
    }

    private func row(_ name: String, _ bytes: UInt64, help: String) -> some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(Formatters.storage(bytes)).monospacedDigit()
        }
        .contentShape(Rectangle())
        .help(help)
    }

    private var isSelected: Binding<Bool> {
        Binding {
            cleaner.selection.contains(kind) && cleaner.group(kind)?.items.isEmpty != true
        } set: { isOn in
            if isOn { cleaner.selection.insert(kind) } else { cleaner.selection.remove(kind) }
        }
    }

    private var symbol: String {
        switch kind {
        case .leftovers: "app.dashed"
        case .logs: "doc.text"
        case .caches: "square.stack.3d.up"
        case .developer: "hammer"
        case .installers: "shippingbox"
        case .backups: "iphone"
        }
    }
}
