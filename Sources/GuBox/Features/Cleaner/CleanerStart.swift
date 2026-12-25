import GuBoxKit
import SwiftUI

/// The Cleaner's first page: Clean up, ready to scan, and a card for each of the other tools.
/// It fills the window, and what is in it grows along.
struct CleanerStart: View {
    let window: CGSize
    let open: (CleanTool) -> Void
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        VStack(spacing: Layout.gridSpacing) {
            CleanUpCard(scale: scale) { open(.cleanUp) }
            VStack(spacing: Layout.gridSpacing) {
                ForEach(CleanTool.cards, id: \.self) { row in
                    HStack(spacing: Layout.gridSpacing) {
                        ForEach(row, id: \.self) { tool in
                            ToolCard(tool: tool, scale: scale) { open(tool) }
                        }
                    }
                }
            }
            if !cleaner.trash.removals.isEmpty { TrashedCard().fixedSize(horizontal: false, vertical: true) }
        }
        .padding(Layout.pagePadding)
        .frame(minHeight: window.height)
    }

    /// 1 in a small window, up to 2 in full screen.
    private var scale: CGFloat { min(max(min(window.width / 700, window.height / 520), 1), 2) }
}

/// What Clean up is for, or what it found, and how full the disk is.
private struct CleanUpCard: View {
    let scale: CGFloat
    let open: () -> Void
    @Environment(Cleaner.self) private var cleaner

    var body: some View {
        CardContainer(minHeight: 0) {
            VStack(alignment: .leading, spacing: 18 * scale) {
                HStack(spacing: 16 * scale) {
                    ToolIcon(tool: .cleanUp, size: 52 * scale)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CleanTool.cleanUp.title).font(.system(size: 17 * scale, weight: .semibold))
                        Text(cleaner.phase == .start ? CleanTool.cleanUp.detail : cleaner.status)
                            .font(.system(size: 6 + 7 * scale))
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
                .controlSize(scale > 1.4 ? .extraLarge : .large)
                DiskBar(scale: scale)
            }
            .padding(12 * scale - 8)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// On its own, as the figures are new every second.
private struct DiskBar: View {
    let scale: CGFloat
    @Environment(SystemMonitor.self) private var monitor

    var body: some View {
        if let disk = monitor.disk {
            VStack(spacing: 6 * scale) {
                BarMeter(segments: [BarSegment(id: "used", label: "", value: disk.usedFraction, tint: CleanTool.cleanUp.tint)], height: 10 * scale, showsLegend: false)
                    .accessibilityHidden(true)
                HStack {
                    Text(L10n.Disk.usedAmount(Formatters.storage(disk.usedCapacity)))
                    Spacer()
                    Text(L10n.Disk.free(Formatters.storage(disk.availableCapacity)))
                }
                .font(.system(size: 6 + 6 * scale))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ToolCard: View {
    let tool: CleanTool
    let scale: CGFloat
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            CardContainer(minHeight: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    ToolIcon(tool: tool, size: 40 * scale)
                    Spacer(minLength: 14)
                    Text(tool.title).font(.system(size: 13 * scale, weight: .semibold))
                    Text(tool.detail)
                        .font(.system(size: 6 + 6 * scale))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8 * scale - 8)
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
