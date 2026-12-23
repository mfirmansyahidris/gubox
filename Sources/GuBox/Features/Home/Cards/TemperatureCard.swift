import GuBoxCore
import GuBoxKit
import SwiftUI

/// Temperatures, and the fans on Macs that have them.
struct TemperatureCard: View {
    let cooling: Cooling

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: cooling.fans.isEmpty ? L10n.Cooling.temperature : L10n.Cooling.temperatureAndFan,
                          symbol: "thermometer.medium", tint: Palette.temperature)
                ForEach(Array(cooling.fans.enumerated()), id: \.offset) { fan in
                    HStack(spacing: 16) {
                        SpinningFan(turnsPerSecond: turns(fan.element))
                            .frame(width: 60, height: 60)
                        BigValue(value: speed(fan.element), caption: state(fan.element))
                    }
                    .accessibilityElement(children: .combine)
                }
                if cooling.isLoaded {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(TemperatureSensor.allCases, id: \.self) { sensor in
                            if let value = cooling.temperatures[sensor] {
                                StatRow(label: label(sensor), value: L10n.StatusItem.temperature(value))
                            }
                        }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    private func speed(_ fan: Fan) -> String {
        fan.speed < 1 ? L10n.Cooling.off : L10n.Cooling.rpm(Int(fan.speed.rounded()).formatted())
    }

    private func state(_ fan: Fan) -> String {
        fan.speed < 1 ? L10n.Cooling.still : L10n.Cooling.ofTop(Formatters.percent(min(1, fan.speed / fan.maximum)))
    }

    /// Slowed down about 40 times: at its real speed the fan would be a blur.
    private func turns(_ fan: Fan) -> Double {
        fan.speed < 1 ? 0 : fan.speed / 60 / 40
    }

    private func label(_ sensor: TemperatureSensor) -> String {
        switch sensor {
        case .chip: L10n.Cooling.chip
        case .ssd: L10n.Cooling.ssd
        case .battery: L10n.Cooling.battery
        }
    }
}
