import LookoutCore
import LookoutKit
import SwiftUI

/// How worn the SSD is.
struct SSDHealthCard: View {
    let wear: DiskWear

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: L10n.DiskWear.health, symbol: "heart.text.square", tint: Palette.disk)
                if let health = wear.health {
                    BigValue(value: Formatters.percent(health.healthFraction), caption: L10n.DiskWear.worn(health.percentUsed))
                    VStack(alignment: .leading, spacing: 6) {
                        StatRow(label: L10n.DiskWear.written, value: Formatters.storage(health.bytesWritten))
                        StatRow(label: L10n.DiskWear.read, value: Formatters.storage(health.bytesRead))
                        StatRow(label: L10n.DiskWear.spare, value: Formatters.percent(Double(health.sparePercent) / 100))
                        StatRow(label: L10n.DiskWear.errors, value: health.mediaErrors.formatted())
                        StatRow(label: L10n.DiskWear.temperature, value: "\(health.temperature) °C")
                    }
                } else {
                    Missing(isLoaded: wear.isLoaded, text: L10n.DiskWear.noHealth)
                }
            }
        }
    }
}

/// Bytes written on each of the last seven days, swap apart from the rest.
struct DiskWritesCard: View {
    let wear: DiskWear
    private static let height: CGFloat = 96

    var body: some View {
        let days = wear.log?.recent(7) ?? []
        CardContainer {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: L10n.DiskWear.perDay, symbol: "calendar", tint: Palette.disk)
                if days.contains(where: { $0.day != nil }) {
                    let top = Double(max(1, days.compactMap { $0.day?.written }.max() ?? 1))
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(days, id: \.date) { column($0.date, $0.day, top: top) }
                    }
                    HStack(spacing: 14) {
                        legend(L10n.Memory.swap, Palette.diskWrite)
                        legend(L10n.DiskWear.rest, Palette.disk)
                    }
                    if days.contains(where: { $0.day?.isEstimate == true }) {
                        Text(L10n.DiskWear.estimate)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Missing(isLoaded: wear.isLoaded, text: L10n.DiskWear.noHistory)
                }
            }
        }
    }

    private func column(_ date: Date, _ day: DiskLog.Day?, top: Double) -> some View {
        let swap = Double(day?.swap ?? 0) / top * Self.height
        let rest = Double((day?.written ?? 0) - (day?.swap ?? 0)) / top * Self.height
        let weekday = date.formatted(.dateTime.weekday(.abbreviated))
        return VStack(spacing: 4) {
            Text(day.map { Int(($0.written + 500_000_000) / 1_000_000_000).formatted() } ?? "–")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            VStack(spacing: 0) {
                Rectangle().fill(Palette.diskWrite).frame(height: swap)
                Rectangle().fill(Palette.disk).frame(height: rest)
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .opacity(day?.isEstimate == true ? 0.5 : 1)
            Text(weekday).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .help(day.map { L10n.DiskWear.dayDetail(Formatters.storage($0.written), Formatters.storage($0.swap)) } ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(weekday)
        .accessibilityValue(day.map { L10n.DiskWear.dayDetail(Formatters.storage($0.written), Formatters.storage($0.swap)) } ?? "–")
    }

    private func legend(_ label: String, _ tint: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 7, height: 7)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The apps that wrote, or read, the most.
struct TopDiskAppsCard: View {
    let wear: DiskWear
    @AppStorage("diskWear.sortsByRead") private var byRead = false

    var body: some View {
        let apps = wear.apps.sorted { amount($0) > amount($1) }.prefix(6)
        let top = Double(max(1, apps.first.map(amount) ?? 1))
        CardContainer {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    CardTitle(title: L10n.DiskWear.topApps, symbol: "list.number", tint: Palette.disk)
                    Spacer()
                    Picker(L10n.DiskWear.topApps, selection: $byRead) {
                        Text(L10n.DiskWear.sortWritten).tag(false)
                        Text(L10n.DiskWear.sortRead).tag(true)
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }
                if apps.isEmpty {
                    Missing(isLoaded: wear.isLoaded, text: L10n.DiskWear.noApps)
                } else {
                    VStack(spacing: 8) {
                        ForEach(apps) { app in
                            VStack(spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(app.name).lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 8)
                                    Text(Formatters.storage(amount(app))).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .font(.callout)
                                GeometryReader { space in
                                    Capsule().fill(Palette.track)
                                    Capsule().fill(Palette.disk).frame(width: max(3, space.size.width * Double(amount(app)) / top))
                                }
                                .frame(height: 3)
                            }
                        }
                    }
                    Text(L10n.DiskWear.appsCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func amount(_ app: AppDiskUse) -> UInt64 { byRead ? app.bytesRead : app.bytesWritten }
}

/// A spinner at first, then why there is nothing.
private struct Missing: View {
    let isLoaded: Bool
    let text: String

    var body: some View {
        if isLoaded {
            Text(text).font(.callout).foregroundStyle(.secondary)
        } else {
            ProgressView().controlSize(.small)
        }
    }
}
