import Foundation
import LookoutKit
import SwiftUI

struct SystemInfoCard: View {
    @Environment(SystemMonitor.self) private var monitor

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: L10n.Metric.systemInfo, symbol: "laptopcomputer", tint: Palette.neutral)
                VStack(alignment: .leading, spacing: 6) {
                    StatRow(label: L10n.Info.chip, value: monitor.info.chip)
                    StatRow(label: L10n.Info.model, value: monitor.info.modelIdentifier)
                    if monitor.info.performanceCores > 0 {
                        StatRow(label: L10n.Info.cores, value: L10n.Info.coresValue(
                            performance: monitor.info.performanceCores,
                            efficiency: monitor.info.efficiencyCores
                        ))
                    }
                    StatRow(label: L10n.Info.memory, value: Formatters.memory(monitor.info.physicalMemory))
                    StatRow(label: L10n.Info.macOS, value: monitor.info.osVersion)
                    StatRow(label: L10n.Info.uptime, value: Formatters.duration(monitor.uptime))
                    StatRow(label: L10n.Info.thermal, value: monitor.thermalState.title)
                    if let footprint = monitor.appMemoryFootprint {
                        StatRow(label: L10n.Info.lookoutMemory, value: Formatters.memory(footprint))
                    }
                }
            }
        }
    }
}

extension ProcessInfo.ThermalState {
    var title: String {
        switch self {
        case .nominal: L10n.Thermal.nominal
        case .fair: L10n.Thermal.fair
        case .serious: L10n.Thermal.serious
        case .critical: L10n.Thermal.critical
        @unknown default: L10n.Thermal.nominal
        }
    }
}
