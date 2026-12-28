import GuBoxKit
import SwiftUI

/// The Cleaner's first page: Clean up, ready to scan, and a card for each of the other tools.
struct CleanerStart: View {
    /// Room for the tools' cards in one row.
    let isWide: Bool
    let open: (CleanTool) -> Void
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        VStack(spacing: Layout.gridSpacing) {
            CleanUpCard { open(.cleanUp) }
            ForEach(isWide ? [CleanTool.cards.flatMap(\.self)] : CleanTool.cards, id: \.self) { row in
                HStack(spacing: Layout.gridSpacing) {
                    ForEach(row, id: \.self) { tool in
                        ToolCard(tool: tool) { open(tool) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if !cleaner.trash.removals.isEmpty { TrashedCard() }
        }
        .padding(Layout.pagePadding)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity)
    }
}

/// What Clean up is for, or what it found, and how full the disk is.
private struct CleanUpCard: View {
    let open: () -> Void
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        CardContainer(minHeight: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ToolIcon(tool: .cleanUp, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CleanTool.cleanUp.title).font(.headline)
                        Text(cleaner.phase == .start ? CleanTool.cleanUp.detail : cleaner.status)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if cleaner.isBusy { ProgressView().controlSize(.small) }
                    if cleaner.phase == .start {
                        Button(L10n.Cleaner.scan) {
                            open()
                            Task { await cleaner.scan() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(cleaner.trash.isWorking)
                    } else {
                        Button(L10n.Cleaner.showResults, action: open).buttonStyle(.borderedProminent)
                    }
                }
                DiskBar()
            }
        }
    }
}

/// On its own, as the figures are new every second.
private struct DiskBar: View {
    @Environment(SystemMonitor.self) private var monitor

    var body: some View {
        if let disk = monitor.disk {
            VStack(spacing: 6) {
                BarMeter(segments: [BarSegment(id: "used", label: "", value: disk.usedFraction, tint: CleanTool.cleanUp.tint)], height: 8, showsLegend: false)
                    .accessibilityHidden(true)
                HStack {
                    Text(L10n.Disk.usedAmount(Formatters.storage(disk.usedCapacity)))
                    Spacer()
                    Text(L10n.Disk.free(Formatters.storage(disk.availableCapacity)))
                }
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ToolCard: View {
    let tool: CleanTool
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            CardContainer(minHeight: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    ToolIcon(tool: tool, size: 32).padding(.bottom, 8)
                    Text(tool.title).font(.headline)
                    Text(tool.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Layout.cardCornerRadius)
                    .strokeBorder(tool.tint, lineWidth: isHovered ? 1.5 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct ToolIcon: View {
    let tool: CleanTool
    let size: CGFloat

    var body: some View {
        Image(systemName: tool.symbol)
            .font(.system(size: size * 0.48))
            .foregroundStyle(tool.tint)
            .frame(width: size, height: size)
            .background(tool.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}
