import AppKit
import LookoutKit
import SwiftUI

/// All options for one metric in the menu bar item.
struct StatusItemDetailForm: View {
    @Environment(AppSettings.self) private var settings
    let metric: StatusMetric

    private var config: StatusItemConfig { settings.statusConfig(for: metric) }

    var body: some View {
        Form {
            Section(L10n.StatusItem.content) {
                Toggle(L10n.StatusItem.showLabel, isOn: binding(\.showsLabel))
                Toggle(L10n.StatusItem.showNumber, isOn: binding(\.showsNumber))
                Picker(L10n.StatusItem.visualization, selection: binding(\.visualization)) {
                    ForEach(metric.supportedVisualizations) { visualization in
                        Text(visualization.title).tag(visualization)
                    }
                }
            }

            Section(L10n.StatusItem.colors) {
                colorRow(L10n.StatusItem.numberColor, keyPath: \.numberColor, fallback: .labelColor)
                colorRow(L10n.StatusItem.visualizationColor, keyPath: \.visualizationColor,
                         fallback: PaletteColor.color(for: metric))
            }

            Section(L10n.StatusItem.spacing) {
                marginRow(L10n.StatusItem.leadingMargin, keyPath: \.leadingMargin)
                marginRow(L10n.StatusItem.trailingMargin, keyPath: \.trailingMargin)
            }

            Section {
                Toggle(L10n.StatusItem.warnAbove, isOn: binding(\.thresholdEnabled))
                thresholdValueRow
                ColorPicker(L10n.StatusItem.warningColor, selection: hexColorBinding(\.thresholdColor),
                            supportsOpacity: false)
            } header: {
                Text(L10n.StatusItem.threshold)
            } footer: {
                Text(metric.usesRateThreshold ? L10n.StatusItem.thresholdFooterNetwork : L10n.StatusItem.thresholdFooter)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button(L10n.StatusItem.reset) { settings.resetStatusConfig(for: metric) }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Rows

    @ViewBuilder
    private var thresholdValueRow: some View {
        if metric.usesRateThreshold {
            Picker(L10n.StatusItem.thresholdValue, selection: binding(\.threshold)) {
                ForEach(StatusMetric.rateThresholds, id: \.self) { rate in
                    Text(Formatters.compactRate(rate)).tag(rate)
                }
            }
        } else {
            LabeledContent(L10n.StatusItem.thresholdValue) {
                HStack {
                    Slider(value: binding(\.threshold), in: 0.05...1, step: 0.05)
                        .frame(width: 160)
                    Text(Formatters.percent(config.threshold))
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
    }

    private func colorRow(_ title: String, keyPath: WritableKeyPath<StatusItemConfig, String?>,
                          fallback: NSColor) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                if config[keyPath: keyPath] != nil {
                    Button(L10n.StatusItem.useDefault) {
                        settings.updateStatusConfig(for: metric) { $0[keyPath: keyPath] = nil }
                    }
                    .controlSize(.small)
                } else {
                    Text(L10n.StatusItem.defaultColor)
                        .foregroundStyle(.secondary)
                }
                ColorPicker(title, selection: optionalColorBinding(keyPath, fallback: fallback), supportsOpacity: false)
                    .labelsHidden()
            }
        }
    }

    private func marginRow(_ title: String, keyPath: WritableKeyPath<StatusItemConfig, Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text(L10n.StatusItem.points(Int(config[keyPath: keyPath])))
                    .monospacedDigit()
                Stepper(title, value: binding(keyPath), in: StatusItemConfig.marginRange, step: 1)
                    .labelsHidden()
            }
        }
    }

    // MARK: - Bindings

    private func binding<Value>(_ keyPath: WritableKeyPath<StatusItemConfig, Value>) -> Binding<Value> {
        Binding(
            get: { config[keyPath: keyPath] },
            set: { value in settings.updateStatusConfig(for: metric) { $0[keyPath: keyPath] = value } }
        )
    }

    private func optionalColorBinding(_ keyPath: WritableKeyPath<StatusItemConfig, String?>,
                                      fallback: NSColor) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: config[keyPath: keyPath].flatMap(NSColor.init(hexString:)) ?? fallback) },
            set: { color in
                settings.updateStatusConfig(for: metric) { $0[keyPath: keyPath] = NSColor(color).hexString }
            }
        )
    }

    private func hexColorBinding(_ keyPath: WritableKeyPath<StatusItemConfig, String>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(hexString: config[keyPath: keyPath]) ?? .systemRed) },
            set: { color in
                guard let hex = NSColor(color).hexString else { return }
                settings.updateStatusConfig(for: metric) { $0[keyPath: keyPath] = hex }
            }
        )
    }
}
