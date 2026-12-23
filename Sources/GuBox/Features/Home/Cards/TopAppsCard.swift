import GuBoxCore
import GuBoxKit
import SwiftUI

/// The apps that use the most of one thing.
struct TopAppsCard: View {
    enum Kind {
        case cpu, memory, network, disk, battery
    }

    let kind: Kind
    let top: TopApps
    private static let count = 5

    var body: some View {
        let apps = (top.apps ?? []).filter { amount($0) >= smallest }.sorted { amount($0) > amount($1) }.prefix(Self.count)
        let most = apps.first.map(amount) ?? 1
        CardContainer {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: title, symbol: "list.number", tint: tint)
                if apps.isEmpty {
                    if top.apps == nil {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(L10n.TopApps.none).font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    VStack(spacing: 8) {
                        ForEach(apps) { row($0.name, text($0), share: amount($0) / most) }
                        // Room for the missing ones, so the page does not move as apps come and go.
                        ForEach(apps.count..<Self.count, id: \.self) { _ in row(" ", " ", share: 0).hidden() }
                    }
                }
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func row(_ name: String, _ value: String, share: Double) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                Text(name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(value).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }
            .font(.callout)
            GeometryReader { space in
                Capsule().fill(Palette.track)
                Capsule().fill(tint).frame(width: max(3, space.size.width * share))
            }
            .frame(height: 3)
        }
    }

    private var title: String {
        switch kind {
        case .cpu: L10n.TopApps.cpu
        case .memory: L10n.TopApps.memory
        case .network: L10n.TopApps.network
        case .disk: L10n.TopApps.disk
        case .battery: L10n.TopApps.battery
        }
    }

    private var tint: Color {
        switch kind {
        case .cpu: Palette.cpu
        case .memory: Palette.memory
        case .network: Palette.download
        case .disk: Palette.disk
        case .battery: Palette.battery
        }
    }

    private var caption: String? {
        switch kind {
        case .cpu, .network: nil
        case .memory: L10n.TopApps.memoryCaption
        case .disk: L10n.TopApps.diskCaption
        case .battery: L10n.TopApps.batteryCaption
        }
    }

    private func amount(_ app: AppUsage) -> Double {
        switch kind {
        case .cpu: app.cpu
        case .memory: Double(app.memory)
        case .network: app.network
        case .disk: Double(app.written)
        case .battery: app.watts
        }
    }

    /// Less than this would show as zero.
    private var smallest: Double {
        switch kind {
        case .cpu: 0.0005
        case .memory, .disk: 1_000_000
        case .network: 1
        case .battery: 0.005
        }
    }

    private func text(_ app: AppUsage) -> String {
        switch kind {
        case .cpu: app.cpu.formatted(.percent.precision(.fractionLength(1)))
        case .memory: Formatters.memory(app.memory)
        case .network: Formatters.rate(app.network)
        case .disk: Formatters.storage(app.written)
        case .battery: L10n.TopApps.watts(app.watts.formatted(.number.precision(.fractionLength(2))))
        }
    }
}
